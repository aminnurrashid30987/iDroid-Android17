// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import GuestHostCore
import UIKit

/// "Save battery": while Android is in front and nothing happens on it, its
/// processors run on the device's efficiency cores (`RestPolicy`). The first
/// touch or key ends that in the loader itself, before Android gets it.
@MainActor
final class IDroidSaver {
    static let shared = IDroidSaver()

    private weak var runtime: LiveRuntime?
    private var task: Task<Void, Never>?
    private var observer: NSObjectProtocol?
    private let readings = GuestReadings(queueLabel: "com.idroid.android17.saver")

    private static var isWanted: Bool {
        UserDefaults.standard.object(forKey: IDroidSaverRow.key) as? Bool ?? true
    }

    /// Android has booted.
    func start(_ runtime: LiveRuntime) {
        stop()
        self.runtime = runtime
        task = Task { [weak self] in
            await self?.lightenMotion()
            await self?.run()
        }
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { _ in
            _ = kernarium_runtime_loader_set_idle_throttle(0)
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        runtime = nil
        _ = kernarium_runtime_loader_set_idle_throttle(0)
    }

    /// Once, so that what the person sets in Android's own settings later stays.
    private func lightenMotion() async {
        let key = "idroid.lightMotion"
        guard Self.isWanted, !UserDefaults.standard.bool(forKey: key), let runtime else { return }
        let result = try? await runtime.operations.shell(BackgroundApps.lightMotionCommand, limit: .seconds(60))
        if result?.exitCode == 0 { UserDefaults.standard.set(true, forKey: key) }
    }

    private func run() async {
        var policy = RestPolicy()
        var last: StatsSample?
        while !Task.isCancelled {
            // Nothing is measured while a touch is too recent to matter.
            let idle = kernarium_runtime_loader_seconds_since_input()
            let allowed = isAllowed
            var frames = Double.infinity
            if allowed, idle >= RestPolicy.inputWaitSooner - 1 {
                let sample = await readings.readStatistics()
                if Task.isCancelled { return }
                if let sample, let before = last, sample.bootIndex == before.bootIndex,
                   sample.timestampNanoseconds > before.timestampNanoseconds,
                   sample.presentedFrames >= before.presentedFrames {
                    let seconds = Double(sample.timestampNanoseconds - before.timestampNanoseconds) / 1e9
                    frames = Double(sample.presentedFrames - before.presentedFrames) / seconds
                }
                last = sample
            } else {
                last = nil
            }
            let process = ProcessInfo.processInfo
            let rests = policy.read(.init(
                allowed: allowed && isAllowed,
                secondsSinceInput: kernarium_runtime_loader_seconds_since_input(),
                framesPerSecond: frames,
                saveSooner: process.isLowPowerModeEnabled || process.thermalState != .nominal))
            _ = kernarium_runtime_loader_set_idle_throttle(rests ? 1 : 0)
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private var isAllowed: Bool {
        guard Self.isWanted, let runtime, !runtime.shuttingDown, runtime.pause.phase == .foreground,
              UIApplication.shared.applicationState == .active
        else { return false }
        let media = runtime.pause.mediaState
        return media.session?.isPlaying != true && media.output.stream != .running
    }
}
