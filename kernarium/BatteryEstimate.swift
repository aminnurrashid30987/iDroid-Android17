// SPDX-License-Identifier: GPL-2.0-or-later

/// iOS gives apps the battery in steps of 5 % (since iOS 17), while its own
/// status bar shows every percent. The moment a step changes tells the percent
/// itself, the person's shortcut may tell it too, and the time between two
/// steps how fast it goes: what is between is estimated from those, and never
/// leaves the step iOS reports.
public struct BatteryEstimate: Sendable {
    public enum Power: Hashable, Sendable {
        case discharging, charging, full
    }

    private var step: Int?
    private var power: Power?
    private var anchor = (level: 0, time: 0.0)
    /// Whether the anchor is a percent that was known, and not a step's middle.
    private var isKnown = false
    /// When the last step changed under the same power.
    private var edge: Double?
    /// Percent a second: a usual speed until two steps have told the real one.
    private var rates: [Power: Double] = [.discharging: 1.0 / 240, .charging: 1.0 / 100]
    private var exactIsFine = false

    public init() {}

    /// The percent to show. `exact` is another source's reading, used only once
    /// it has shown to be finer than iOS's steps; `now` is in seconds.
    public mutating func read(reported: Int, exact: Int?, power: Power, now: Double) -> Int {
        guard (0...100).contains(reported) else { return reported }
        if reported % 5 != 0 {
            step = nil
            self.power = nil
            edge = nil
            isKnown = false
            return reported
        }
        let range = Self.range(of: reported)
        let shown = step == nil ? reported : estimate(at: now)
        if power != self.power {
            edge = nil
            anchor = (clamped(shown, range), now)
        } else if let step, step != reported {
            if reported - step == (power == .charging ? 5 : -5) {
                if let edge, now > edge { rates[power] = 5 / (now - edge) }
                edge = now
                anchor = (power == .charging ? range.lowerBound : range.upperBound, now)
                isKnown = true
            } else {
                edge = nil
                anchor = (reported, now)
                isKnown = false
            }
        }
        step = reported
        self.power = power
        if let exact, (reported - 3...reported + 3).contains(exact) {
            if exact % 5 != 0 { exactIsFine = true }
            if exactIsFine {
                anchor = (exact, now)
                isKnown = true
                return exact
            }
        }
        if power == .full { return reported }
        return clamped(estimate(at: now), range)
    }

    /// The percent as iOS's own status bar has it now. Taken only where it
    /// agrees with the step iOS reports; `read` comes before it.
    public mutating func match(_ level: Int, now: Double) -> Bool {
        guard let step, (step - 3...step + 3).contains(level), (0...100).contains(level) else { return false }
        anchor = (level, now)
        isKnown = true
        return true
    }

    private func estimate(at now: Double) -> Int {
        guard isKnown, let power, let rate = rates[power] else { return anchor.level }
        let moved = Int(min(5, max(0, now - anchor.time) * rate))
        return power == .charging ? anchor.level + moved : anchor.level - moved
    }

    private static func range(of step: Int) -> ClosedRange<Int> {
        max(0, step - 2)...min(100, step + 2)
    }

    private func clamped(_ level: Int, _ range: ClosedRange<Int>) -> Int {
        min(max(level, range.lowerBound), range.upperBound)
    }
}
