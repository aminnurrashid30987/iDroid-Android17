// SPDX-License-Identifier: GPL-2.0-or-later

import AppIntents

/// For the person's own automation in Shortcuts ("When iDroid is opened"):
/// Shortcuts can read the battery's percent, which iOS gives apps only in
/// steps of 5, and hands it over here.
struct MatchBatteryIntent: AppIntent {
    static let title: LocalizedStringResource = "Match Battery Percentage"
    static let description = IntentDescription(
        "Gives Android the battery percentage of this device. Use it after Get Battery Level.")
    static let openAppWhenRun = false

    @Parameter(title: "Battery Level")
    var level: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Match Android's battery to \(\.$level)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        // Percent, or the same as a part of one.
        let percent = level > 0 && level < 1 ? level * 100 : level
        if (0...100).contains(percent) { IDroidHostStatus.shared.match(Int(percent.rounded())) }
        return .result()
    }
}
