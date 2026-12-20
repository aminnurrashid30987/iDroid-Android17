// SPDX-License-Identifier: GPL-2.0-or-later

import CryptoKit
import Foundation
import Testing
@testable import AndariumCore

@Suite struct AndroidSystemStoreTests {
    private final class Place: Sendable {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("system-store-\(UUID().uuidString)")
        let content: Data
        var bundled: URL { base.appendingPathComponent("app/andarium-system") }
        var root: URL { base.appendingPathComponent("Library/AndroidSystem") }

        init(seed: UInt8 = 7) throws {
            content = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0 &* 31) &+ seed })
            try layOut(content)
        }

        func layOut(_ content: Data) throws {
            let sha = SHA256.hash(data: content).map { String(format: "%02x", $0) }.joined()
            try write("release-manifest.json", "{}")
            try write("boot/kernel-command-line.txt", "init=/init")
            try write("guest/partition-layout.json",
                      "{\"system_disk\":{\"size_bytes\":\(content.count),\"sha256\":\"\(sha)\"}}")
        }

        func write(_ name: String, _ text: String) throws {
            let url = bundled.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        func store(_ build: String = "23") -> AndroidSystemStore {
            AndroidSystemStore(bundled: bundled, root: root, build: build)
        }

        func fetch(_ content: Data) -> AndroidSystemStore.Fetch {
            { range in (content.subdata(in: Int(range.lowerBound)..<Int(range.upperBound) + 1), 206) }
        }
    }

    private static let space: Int64 = 1 << 40

    @Test func theAppsOwnDiskIsUsedWhereItHasOne() throws {
        let place = try Place()
        try place.write("guest/system.img", "disk")
        #expect(try place.store().ready() == place.bundled)
    }

    @Test func downloadsChecksAndKeeps() async throws {
        let place = try Place()
        #expect(try place.store().ready() == nil)
        let folder = try await place.store().download(
            part: 3_000, free: Self.space, fetch: place.fetch(place.content)) { _ in }
        #expect(try Data(contentsOf: folder.appendingPathComponent("guest/system.img")) == place.content)
        #expect(try String(contentsOf: folder.appendingPathComponent("boot/kernel-command-line.txt"), encoding: .utf8)
            == "init=/init")
        #expect(try place.store().ready() == folder)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("guest/system.img.part").path))
    }

    @Test func goesOnWhereItStopped() async throws {
        struct Lost: Error {}
        let place = try Place()
        let whole = place.fetch(place.content)
        await #expect(throws: Lost.self) {
            _ = try await place.store().download(part: 3_000, free: Self.space, fetch: { range in
                if range.lowerBound >= 6_000 { throw Lost() }
                return try await whole(range)
            }) { _ in }
        }
        #expect(place.store().downloaded() == 6_000)
        #expect(try place.store().ready() == nil)
        _ = try await place.store().download(part: 3_000, free: Self.space, fetch: { range in
            #expect(range.lowerBound >= 6_000)
            return try await whole(range)
        }) { _ in }
        #expect(try place.store().ready() != nil)
    }

    @Test func aDamagedOrRefusedDownloadIsNeverUsed() async throws {
        let place = try Place()
        let wrong = Data(count: place.content.count)
        await #expect(throws: AndroidSystemStore.Problem.damaged) {
            _ = try await place.store().download(part: 3_000, free: Self.space, fetch: place.fetch(wrong)) { _ in }
        }
        #expect(place.store().downloaded() == 0)
        await #expect(throws: AndroidSystemStore.Problem.answer(404)) {
            _ = try await place.store().download(part: 3_000, free: Self.space, fetch: { _ in (Data("no".utf8), 404) }) { _ in }
        }
        #expect(try place.store().ready() == nil)
    }

    @Test func saysHowMuchSpaceIsMissing() async throws {
        let place = try Place()
        await #expect(throws: AndroidSystemStore.Problem.space(needed: 10_000 + (512 << 20))) {
            _ = try await place.store().download(free: 1_000, fetch: place.fetch(place.content)) { _ in }
        }
    }

    @Test func anUpdateOfTheAppKeepsTheDiskAndRenewsTheRest() async throws {
        let place = try Place()
        let folder = try await place.store().download(
            free: Self.space, fetch: place.fetch(place.content)) { _ in }
        try place.write("boot/kernel-command-line.txt", "init=/init new")
        #expect(try place.store("24").ready() == folder)
        #expect(try String(contentsOf: folder.appendingPathComponent("boot/kernel-command-line.txt"), encoding: .utf8)
            == "init=/init new")
    }

    @Test func aNewSystemReplacesTheOldOneOnlyWhenItIsThere() async throws {
        let place = try Place()
        let old = try await place.store().download(free: Self.space, fetch: place.fetch(place.content)) { _ in }
        let next = Data(place.content.reversed())
        try place.layOut(next)
        #expect(try place.store("25").ready() == nil)
        #expect(FileManager.default.fileExists(atPath: old.path))
        let new = try await place.store("25").download(free: Self.space, fetch: place.fetch(next)) { _ in }
        #expect(new != old)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }
}
