// SPDX-License-Identifier: GPL-2.0-or-later

/// iOS gives apps the battery in steps of 5 % (since iOS 17), while its own
/// status bar shows every percent. The moment a step changes tells the percent
/// itself, and the time between two steps how fast it goes: what is between is
/// estimated from those, and never leaves the step iOS reports.
public struct BatteryEstimate: Sendable {
    public enum Power: Equatable, Sendable {
        case discharging, charging, full
    }

    private var step: Int?
    private var power: Power?
    private var anchor = (level: 0, time: 0.0)
    /// When the last step changed under the same power.
    private var edge: Double?
    /// Percent a second.
    private var rate = 0.0
    private var exactIsFine = false

    public init() {}

    /// The percent to show. `exact` is another source's reading, used only once
    /// it has shown to be finer than iOS's steps; `now` is in seconds.
    public mutating func read(reported: Int, exact: Int?, power: Power, now: Double) -> Int {
        guard (0...100).contains(reported) else { return reported }
        if reported % 5 != 0 {
            self = BatteryEstimate()
            return reported
        }
        let range = max(0, reported - 2)...min(100, reported + 2)
        let shown = step == nil ? reported : estimate(at: now)
        if power != self.power {
            // The old speed says nothing about the new direction.
            edge = nil
            rate = 0
            anchor = (clamped(shown, range), now)
        } else if let step, step != reported {
            let forward = power == .charging ? 5 : -5
            if reported - step == forward {
                if let edge, now > edge { rate = 5 / (now - edge) }
                edge = now
                anchor = (power == .charging ? range.lowerBound : range.upperBound, now)
            } else {
                edge = nil
                rate = 0
                anchor = (reported, now)
            }
        }
        step = reported
        self.power = power
        if let exact, (reported - 3...reported + 3).contains(exact) {
            if exact % 5 != 0 { exactIsFine = true }
            if exactIsFine {
                anchor = (exact, now)
                return exact
            }
        }
        if power == .full { return reported }
        return clamped(estimate(at: now), range)
    }

    private func estimate(at now: Double) -> Int {
        let moved = Int(min(5, max(0, now - anchor.time) * rate))
        return power == .charging ? anchor.level + moved : anchor.level - moved
    }

    private func clamped(_ level: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(level, range.lowerBound), range.upperBound)
    }
}
