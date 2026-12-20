// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import GuestHostCore
import UIKit

/// Has Android compile the person's apps, one at a time, while this device charges with Android in front and nobody
/// touches it (`AppTuneUp`). Part of "Save battery". Never behind other apps, where iOS ends an app that computes.
@MainActor
final class IDroidTuneUp {
    static let shared = IDroidTuneUp()

    /// The screen stays on while apps are due: iOS would pause Android otherwise.
    private(set) static var holdsScreen = false
    private static let key = "idroid.tunedApps"

    private weak var runtime: LiveRuntime?
    private var task: Task<Void, Never>?

    /// Android has booted.
    func start(_ runtime: LiveRuntime) {
        stop()
        self.runtime = runtime
        task = Task { [weak self] in await self?.run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        runtime = nil
        Self.holdsScreen = false
    }

    private var mayRun: Bool {
        guard UserDefaults.standard.object(forKey: IDroidSaverRow.key) as? Bool ?? true,
              let runtime, !runtime.shuttingDown, runtime.pause.phase == .foreground, runtime.pause.guestCanBeAsked,
              UIApplication.shared.applicationState == .active, isCharging
        else { return false }
        let process = ProcessInfo.processInfo
        let media = runtime.pause.mediaState
        return HostThermalState(process.thermalState) <= .fair && !process.isLowPowerModeEnabled
            && media.session?.isPlaying != true && media.output.stream != .running
    }

    private var isCharging: Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        return [.charging, .full].contains(UIDevice.current.batteryState)
    }

    private func run() async {
        // Android is busy enough after its start.
        try? await Task.sleep(for: .seconds(120))
        var held = 0.0
        var due: [(package: String, version: String)]?
        while !Task.isCancelled {
            if !isCharging {
                held = 0
                due = nil
            }
            guard mayRun else {
                Self.holdsScreen = false
                try? await Task.sleep(for: .seconds(10))
                continue
            }
            if due == nil {
                let list = try? await runtime?.operations.shell(AppTuneUp.listCommand, limit: .seconds(60))
                if let list, list.exitCode == 0 {
                    due = AppTuneUp.due(AppTuneUp.parse(list.text), done: done, now: Date.now.timeIntervalSince1970)
                }
            }
            guard let next = due?.first else {
                Self.holdsScreen = false
                try? await Task.sleep(for: .seconds(60))
                continue
            }
            Self.holdsScreen = held < AppTuneUp.screenBound
            let began = ContinuousClock.now
            if kernarium_runtime_loader_seconds_since_input() >= AppTuneUp.untouched,
               let command = AppTuneUp.command(next.package), let runtime {
                let result = try? await runtime.operations.shell(command, limit: .seconds(600))
                due?.removeFirst()
                if result?.exitCode == 0 {
                    var all = done
                    all[next.package] = .init(version: next.version, at: Date.now.timeIntervalSince1970)
                    UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.key)
                    print("iDroid: an app was compiled, \(due?.count ?? 0) left")
                }
            }
            try? await Task.sleep(for: .seconds(5))
            let spent = (ContinuousClock.now - began).components
            held += Double(spent.seconds)
        }
        Self.holdsScreen = false
    }

    private var done: [String: AppTuneUp.Done] {
        UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([String: AppTuneUp.Done].self, from: $0) } ?? [:]
    }
}
