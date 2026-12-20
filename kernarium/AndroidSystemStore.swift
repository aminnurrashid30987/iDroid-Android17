// SPDX-License-Identifier: GPL-2.0-or-later

import CryptoKit
import Foundation

/// Android's read-only system disk, kept outside the app so that an update of
/// iDroid does not carry it again. The app has the small files of the release
/// and knows the disk's size and SHA-256 (`partition-layout.json`); the disk is
/// downloaded once, checked, and kept beside copies of the small files, laid
/// out as the release in the app would be. The person's own disk is elsewhere
/// (`Library/Guest`) and nothing here touches it.
public struct AndroidSystemStore: Sendable {
    public struct Disk: Equatable, Sendable {
        public var size: Int64
        public var sha256: String
    }

    public enum Problem: Error, Equatable, LocalizedError {
        case unreadable
        case space(needed: Int64)
        case answer(Int)
        case damaged

        public var errorDescription: String? {
            switch self {
            case .unreadable: "This copy of iDroid is incomplete. Install it again."
            case .space(let needed):
                "There is not enough free space. \(ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)) is needed."
            case .answer(let status): "The server did not send the file (\(status)). Try again later."
            case .damaged: "The download was damaged and was removed. Try again."
            }
        }
    }

    /// One part of the file: its bytes and the HTTP status.
    public typealias Fetch = @Sendable (_ range: ClosedRange<Int64>) async throws -> (Data, Int)

    static let diskPath = "guest/system.img"
    static let layoutPath = "guest/partition-layout.json"
    static let stampName = "app-build"

    /// The release in the app, with or without the disk.
    public let bundled: URL
    /// Where systems are kept, each in a folder named after its disk.
    public let root: URL
    /// The app's build: its small files are copied again when it changes.
    public let build: String

    public init(bundled: URL, root: URL, build: String) {
        self.bundled = bundled
        self.root = root
        self.build = build
    }

    private var files: FileManager { .default }

    public func disk() throws -> Disk {
        guard let data = try? Data(contentsOf: bundled.appendingPathComponent(Self.layoutPath)),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let system = object["system_disk"] as? [String: Any],
              let size = (system["size_bytes"] as? NSNumber)?.int64Value, size > 0,
              let sha = system["sha256"] as? String, sha.count == 64, sha.allSatisfy(\.isHexDigit)
        else { throw Problem.unreadable }
        return Disk(size: size, sha256: sha.lowercased())
    }

    /// The name of a system, in its folder and in its download's address.
    public static func name(of disk: Disk) -> String { String(disk.sha256.prefix(12)) }

    private func folder(of disk: Disk) -> URL {
        root.appendingPathComponent(Self.name(of: disk), isDirectory: true)
    }

    /// The release to run: the app's own where it has the disk, else the kept
    /// one, made ready for this build. Nil while the disk is to be downloaded.
    public func ready() throws -> URL? {
        if files.fileExists(atPath: bundled.appendingPathComponent(Self.diskPath).path) { return bundled }
        let disk = try self.disk()
        let folder = self.folder(of: disk)
        guard size(of: folder.appendingPathComponent(Self.diskPath)) == disk.size else { return nil }
        try copySmallFiles(to: folder)
        return folder
    }

    /// Bytes an interrupted download left, to go on from.
    public func downloaded() -> Int64 {
        guard let disk = try? self.disk() else { return 0 }
        return min(size(of: partial(in: folder(of: disk))), disk.size)
    }

    /// Downloads what is missing, checks the whole, and returns the release.
    /// Older systems go only then.
    public func download(
        part: Int64 = 16 << 20, free: Int64, fetch: Fetch, progress: @Sendable (Int64) async -> Void
    ) async throws -> URL {
        let disk = try self.disk()
        let folder = self.folder(of: disk)
        let partial = self.partial(in: folder)
        try files.createDirectory(at: partial.deletingLastPathComponent(), withIntermediateDirectories: true)
        var kept = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? kept.setResourceValues(values)
        if !files.fileExists(atPath: partial.path) { files.createFile(atPath: partial.path, contents: nil) }
        let handle = try FileHandle(forWritingTo: partial)
        defer { try? handle.close() }
        var have = Int64(try handle.seekToEnd())
        if have > disk.size {
            try handle.truncate(atOffset: 0)
            have = 0
        }
        // Room for what is missing, and some for Android itself.
        let needed = disk.size - have + (512 << 20)
        guard free >= needed else { throw Problem.space(needed: needed) }
        await progress(have)
        while have < disk.size {
            try Task.checkCancellation()
            let range = have...min(have + part, disk.size) - 1
            let (data, status) = try await fetch(range)
            guard status == 206, Int64(data.count) == range.upperBound - range.lowerBound + 1 else {
                throw Problem.answer(status)
            }
            try handle.write(contentsOf: data)
            have += Int64(data.count)
            await progress(have)
        }
        try handle.synchronize()
        guard try Self.sha256(of: partial) == disk.sha256 else {
            try? files.removeItem(at: partial)
            throw Problem.damaged
        }
        let target = folder.appendingPathComponent(Self.diskPath)
        try? files.removeItem(at: target)
        try files.moveItem(at: partial, to: target)
        guard let release = try ready() else { throw Problem.unreadable }
        for other in (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        where other.lastPathComponent != folder.lastPathComponent {
            try? files.removeItem(at: other)
        }
        return release
    }

    private func partial(in folder: URL) -> URL { folder.appendingPathComponent(Self.diskPath + ".part") }

    private func size(of url: URL) -> Int64 {
        ((try? files.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// The release's other files, from this build of the app.
    private func copySmallFiles(to folder: URL) throws {
        let stamp = folder.appendingPathComponent(Self.stampName)
        if (try? String(contentsOf: stamp, encoding: .utf8)) == build { return }
        try? files.removeItem(at: stamp)
        guard let names = files.enumerator(atPath: bundled.path)?.allObjects as? [String] else { throw Problem.unreadable }
        for name in names where name != Self.diskPath {
            let source = bundled.appendingPathComponent(name)
            var isFolder: ObjCBool = false
            guard files.fileExists(atPath: source.path, isDirectory: &isFolder) else { continue }
            let target = folder.appendingPathComponent(name)
            if isFolder.boolValue {
                try files.createDirectory(at: target, withIntermediateDirectories: true)
            } else {
                try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(contentsOf: source).write(to: target, options: .atomic)
            }
        }
        try Data(build.utf8).write(to: stamp, options: .atomic)
    }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while try autoreleasepool(invoking: {
            guard let data = try handle.read(upToCount: 4 << 20), !data.isEmpty else { return false }
            hash.update(data: data)
            return true
        }) {}
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
