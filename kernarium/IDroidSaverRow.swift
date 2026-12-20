// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI

/// "Save battery" in Settings, on unless the person turns it off (`IDroidSaver`).
struct IDroidSaverRow: View {
    nonisolated static let key = "idroid.saveBattery"
    @AppStorage(Self.key) private var on = true

    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 12) {
                IconTile(symbol: "leaf.fill", color: .green)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "Save battery")
                    Text(verbatim: "Android slows down while you are not touching it and its screen is still. It is back at full speed at your next touch.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("save-battery")
    }
}
