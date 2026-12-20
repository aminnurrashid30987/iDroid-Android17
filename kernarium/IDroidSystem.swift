// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import SwiftUI
import UIKit

/// Android's system disk, which iDroid downloads once (`AndroidSystemStore`).
enum IDroidSystem {
    static var store: AndroidSystemStore? {
        guard let resources = Bundle.main.resourceURL,
              let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
        else { return nil }
        // Not in Application Support: the guest's kernel takes no path with a space.
        return AndroidSystemStore(
            bundled: resources.appendingPathComponent("andarium-system"),
            root: library.appendingPathComponent("AndroidSystem", isDirectory: true),
            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")
    }

    /// The release this launch runs: the app's folder where nothing is kept,
    /// and what is missing is then said as for an incomplete app.
    static func folder(bundled: URL?) -> URL? {
        (try? store?.ready()) ?? bundled
    }

    static var isMissing: Bool {
        guard let store else { return false }
        do { return try store.ready() == nil } catch { return false }
    }

    static func address(of disk: AndroidSystemStore.Disk) -> URL? {
        URL(string: "https://github.com/aminnurrashid30987/iDroid-Android17/releases/download/"
            + "idroid-system-\(AndroidSystemStore.name(of: disk))/system.img")
    }
}

/// Shown in place of Home until the system is there.
struct IDroidSystemView: View {
    let store: AndroidSystemStore
    /// Opens Home; false where this process already stands without a system.
    let ready: @MainActor () -> Bool

    @State private var have: Int64 = 0
    @State private var total: Int64 = 0
    @State private var problem: String?
    @State private var work: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(verbatim: "Download Android")
                .font(.title.bold())
            Text(verbatim: "iDroid needs Android\u{2019}s system files (\(size(total))). They are downloaded once, and iDroid updates are small from now on. Your apps and data in Android stay as they are.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            if work != nil {
                ProgressView(value: Double(have), total: Double(max(total, 1)))
                Text(verbatim: have < total ? "\(size(have)) of \(size(total))" : "Checking the download\u{2026}")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text(verbatim: "Keep iDroid open. If it stops, it goes on from the same place.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                if let problem {
                    Text(verbatim: problem)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
                Button(action: start) {
                    Text(verbatim: have > 0 ? "Continue download" : "Download")
                        .frame(maxWidth: 280)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Text(verbatim: "Wi-Fi is recommended.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(32)
        .frame(maxWidth: 560)
        .onAppear {
            total = (try? store.disk().size) ?? 0
            have = store.downloaded()
        }
    }

    private func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func start() {
        guard work == nil else { return }
        problem = nil
        UIApplication.shared.isIdleTimerDisabled = true
        let store = store
        work = Task { @MainActor in
            do {
                let disk = try store.disk()
                guard let address = IDroidSystem.address(of: disk) else { throw AndroidSystemStore.Problem.unreadable }
                let free = try FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())[.systemFreeSize]
                let space = (free as? NSNumber)?.int64Value ?? 0
                let configuration = URLSessionConfiguration.ephemeral
                configuration.waitsForConnectivity = true
                configuration.timeoutIntervalForRequest = 60
                configuration.urlCache = nil
                let session = URLSession(configuration: configuration)
                defer { session.invalidateAndCancel() }
                let shown: @MainActor @Sendable (Int64) -> Void = { have = $0 }
                try await Task.detached {
                    _ = try await store.download(free: space, fetch: { range in
                        try await Self.part(range, of: address, in: session)
                    }, progress: { await shown($0) })
                }.value
                UIApplication.shared.isIdleTimerDisabled = false
                if !ready() {
                    problem = "Android is ready. Close iDroid and open it again."
                    have = total
                    work = nil
                }
            } catch {
                UIApplication.shared.isIdleTimerDisabled = false
                problem = error.localizedDescription
                have = store.downloaded()
                work = nil
            }
        }
    }

    /// One part, asked for again a few times: iOS drops connections when the
    /// device locks or changes networks.
    private nonisolated static func part(
        _ range: ClosedRange<Int64>, of address: URL, in session: URLSession
    ) async throws -> (Data, Int) {
        var request = URLRequest(url: address)
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        var tries = 0
        while true {
            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status < 500 || tries >= 4 { return (data, status) }
            } catch let error as URLError where tries < 4 && error.code != .cancelled {
                _ = error
            }
            tries += 1
            try await Task.sleep(for: .seconds(2 * tries))
        }
    }
}
