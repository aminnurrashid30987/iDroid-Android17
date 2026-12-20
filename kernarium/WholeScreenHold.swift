// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// An iPhone's screen does not change during a session: no window, no turn, no fold. iOS still reports other
/// sizes and insets for a moment while the phone locks, unlocks or takes the app's picture for the app switcher,
/// and Android followed each of them. Under Whole screen a session keeps the screen it has.
public enum WholeScreenHold {
    /// Whether Android keeps the whole screen whatever the exchanges with it come to.
    public static func holds(_ screen: ScreenReading?, area: ScreenArea, recovery: Bool) -> Bool {
        guard !recovery, area == .whole, let screen else { return false }
        return isWhole(screen)
    }

    /// Whether `new` is put aside for `held`, the reading the session has.
    public static func keeps(_ held: ScreenReading?, over new: ScreenReading?, inSession: Bool) -> Bool {
        guard inSession, let held, isWhole(held) else { return false }
        guard let new, isWhole(new) else { return true }
        return new.window == held.window
    }

    /// A phone's whole screen, with every reading agreeing.
    private static func isWhole(_ screen: ScreenReading) -> Bool {
        screen.device == .phone && !screen.pose.folds && screen.fillsScreen && screen.isSettled
            && screen.window.height > screen.window.width && screen.safeArea.maxY < screen.window.maxY
            && screen.areaDisplay == .withHousing
    }
}
