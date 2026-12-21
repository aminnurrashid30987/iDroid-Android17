// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import CoreTelephony
import Network
import ObjectiveC
import UIKit
import os

/// Android's status bar shows this device's own state: Wi-Fi or mobile data as
/// iOS uses it, and the battery to the percent as far as iOS lets an app know.
@MainActor
final class IDroidHostStatus {
    static let shared = IDroidHostStatus()

    private weak var runtime: LiveRuntime?
    private var task: Task<Void, Never>?
    private var monitor: NWPathMonitor?
    private var path: NWPath?
    private var observers: [NSObjectProtocol] = []
    private let telephony = CTTelephonyNetworkInfo()
    private var battery = BatteryEstimate()

    /// Android has booted.
    func start(_ runtime: LiveRuntime) {
        stop()
        self.runtime = runtime
        BatteryReading.install()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in IDroidHostStatus.shared.path = path }
        }
        monitor.start(queue: DispatchQueue(label: "com.idroid.android17.network", qos: .utility))
        self.monitor = monitor
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                // Not the one sent below.
                if note.userInfo?[BatteryReading.ownNotice] != nil { return }
                MainActor.assumeIsolated { IDroidHostStatus.shared.readBattery() }
            })
        }
        task = Task { [weak self] in await self?.run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        monitor?.cancel()
        monitor = nil
        path = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        runtime = nil
    }

    private func run() async {
        var shown: HostNetwork?
        var before: HostNetwork?
        var turn = 0
        var told: HostLook?
        while !Task.isCancelled {
            if turn % 20 == 0 { readBattery() }
            turn += 1
            if let runtime, runtime.pause.phase == .foreground, runtime.pause.guestCanBeAsked {
                let look = HostLook(
                    dark: UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.traitCollection.userInterfaceStyle == .dark,
                    lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled)
                if let command = look.command(after: told),
                   let result = try? await runtime.operations.shell(command, limit: .seconds(30)),
                   result.exitCode == 0 {
                    told = look
                }
            }
            if let runtime, runtime.pause.phase == .foreground, runtime.pause.guestCanBeAsked, let now = network {
                // A phone between two cells changes its mind: twice the same first.
                let isSteady = shown == nil || before?.looksLike(now) == true
                before = now
                if isSteady, shown?.looksLike(now) != true {
                    let result = try? await runtime.operations.shell(now.command, limit: .seconds(60))
                    if result?.exitCode == 0 {
                        shown = now
                        print("iDroid: status bar follows the network")
                    } else {
                        // The helper app may not be installed yet.
                        try? await Task.sleep(for: .seconds(15))
                    }
                }
            }
            try? await Task.sleep(for: .seconds(3))
        }
    }

    private var network: HostNetwork? {
        guard let path else { return nil }
        guard path.status == .satisfied else { return HostNetwork.none }
        guard path.usesInterfaceType(.cellular) else { return .wifi }
        let radios = telephony.serviceCurrentRadioAccessTechnology
        let radio = telephony.dataServiceIdentifier.flatMap { radios?[$0] }
        return .cellular(radio ?? (radios?.count == 1 ? radios?.values.first : nil))
    }

    /// The percent iOS itself shows, from the person's shortcut.
    func match(_ level: Int) {
        BatteryReading.install()
        readBattery()
        if battery.match(level, now: Date.now.timeIntervalSinceReferenceDate) { readBattery() }
    }

    private func readBattery() {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let power: BatteryEstimate.Power
        switch device.batteryState {
        case .charging: power = .charging
        case .full: power = .full
        case .unplugged: power = .discharging
        default: return
        }
        let reported = BatteryReading.reported(device)
        guard reported >= 0 else { return }
        let level = battery.read(
            reported: Int((reported * 100).rounded()), exact: BatteryReading.exact(), power: power,
            now: Date.now.timeIntervalSinceReferenceDate)
        guard BatteryReading.show(level) else { return }
        NotificationCenter.default.post(
            name: UIDevice.batteryLevelDidChangeNotification, object: device,
            userInfo: [BatteryReading.ownNotice: true])
    }
}

/// The engine reads `UIDevice.batteryLevel` for Android's battery. That answer
/// is replaced, in this app only, by the estimate.
private enum BatteryReading {
    nonisolated static let ownNotice = "idroid.battery"
    private typealias Getter = @convention(c) (AnyObject, Selector) -> Float
    private nonisolated static let shown = OSAllocatedUnfairLock<Int?>(initialState: nil)
    private nonisolated static var selector: Selector { NSSelectorFromString("batteryLevel") }
    @MainActor private static var original: Getter?

    @MainActor static func install() {
        guard original == nil, let type = object_getClass(UIDevice.current),
              let method = class_getInstanceMethod(type, selector) else { return }
        let getter = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        original = getter
        let block: @convention(block) (AnyObject) -> Float = { device in
            let reported = getter(device, BatteryReading.selector)
            // Never far from what iOS says, whatever the estimate does.
            guard reported >= 0, let level = BatteryReading.shown.withLock({ $0 }),
                  abs(Float(level) / 100 - reported) < 0.04 else { return reported }
            return Float(level) / 100
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    @MainActor static func reported(_ device: UIDevice) -> Float {
        original?(device, selector) ?? device.batteryLevel
    }

    /// Whether that is another level than before.
    static func show(_ level: Int) -> Bool {
        shown.withLock { old in
            defer { old = level }
            return old != level
        }
    }

    /// The system's power source list, which may be finer than UIKit's level,
    /// or nil where iOS gives an app none.
    static func exact() -> Int? {
        guard let kit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let copyInfo = dlsym(kit, "IOPSCopyPowerSourcesInfo"),
              let copyList = dlsym(kit, "IOPSCopyPowerSourcesList"),
              let describe = dlsym(kit, "IOPSGetPowerSourceDescription") else { return nil }
        typealias CopyInfo = @convention(c) () -> Unmanaged<CFTypeRef>?
        typealias CopyList = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
        typealias Describe = @convention(c) (CFTypeRef, CFTypeRef) -> Unmanaged<CFDictionary>?
        guard let info = unsafeBitCast(copyInfo, to: CopyInfo.self)()?.takeRetainedValue(),
              let list = unsafeBitCast(copyList, to: CopyList.self)(info)?.takeRetainedValue() as? [AnyObject]
        else { return nil }
        for source in list {
            guard let words = unsafeBitCast(describe, to: Describe.self)(info, source)?
                .takeUnretainedValue() as? [String: Any],
                words["Type"] as? String == "InternalBattery",
                let level = words["Current Capacity"] as? Int,
                let most = words["Max Capacity"] as? Int, most > 0 else { continue }
            return Int((Double(level) * 100 / Double(most)).rounded())
        }
        return nil
    }
}
