// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Android follows two of this device's own choices that save power: the dark appearance, whose black pixels an
/// OLED screen leaves off, and Low Power Mode, which becomes Android's battery saver. Each is told only when it
/// changes on this device, so what the person sets in Android stays until then.
public struct HostLook: Equatable, Sendable {
    public var dark: Bool
    public var lowPower: Bool

    public init(dark: Bool, lowPower: Bool) {
        self.dark = dark
        self.lowPower = lowPower
    }

    /// What to tell Android, coming from `before` (nil: nothing told yet in this boot). Nil when nothing changed.
    public func command(after before: HostLook?) -> String? {
        var parts: [String] = []
        if before?.dark != dark { parts.append("cmd uimode night \(dark ? "yes" : "no") >/dev/null") }
        if before?.lowPower != lowPower { parts.append("settings put global low_power \(lowPower ? 1 : 0)") }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }
}
