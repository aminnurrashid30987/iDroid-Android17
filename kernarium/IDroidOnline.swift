// SPDX-License-Identifier: GPL-2.0-or-later

import SwiftUI
import UserNotifications

/// "Keep Android online": Android runs on behind iDroid, and its
/// notifications and calls are shown by iOS.
enum IDroidOnline {
    static let key = "idroid.keepOnline"
    /// iOS is about to suspend iDroid: Android is paused properly first, until
    /// the person comes back.
    static var suspended = false

    static var isWanted: Bool { UserDefaults.standard.bool(forKey: key) }
    static var isOn: Bool { isWanted && !suspended }
}

struct IDroidOnlineRow: View {
    @AppStorage(IDroidOnline.key) private var on = false
    @State private var refused = false
    var padded = true

    var body: some View {
        Toggle(isOn: $on) {
            HStack(spacing: 12) {
                IconTile(symbol: "bell.badge.fill")
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: "Keep Android online")
                    Text(verbatim: refused
                        ? "Allow notifications for iDroid in iOS Settings"
                        : "Get Android notifications and calls while you use other apps. Uses more battery.")
                        .font(.footnote)
                        .foregroundStyle(refused ? Color.red : Color.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, padded ? 16 : 0)
        .padding(.vertical, padded ? 10 : 2)
        .task(id: on) {
            guard on else {
                refused = false
                return
            }
            let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            refused = allowed != true
        }
    }
}
