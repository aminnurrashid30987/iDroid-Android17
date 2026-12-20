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

    /// Hands a reply to Android while a guest runs (`IDroidOnlineBridge`).
    static var reply: ((_ key: String, _ text: String) async -> Bool)?

    static let replyCategory = "idroid.message"
    fileprivate nonisolated static let replyAction = "idroid.reply"
    private static let delegate = IDroidNotificationDelegate()

    /// At launch, before iOS hands over a reply.
    static func prepare() {
        let center = UNUserNotificationCenter.current()
        center.delegate = delegate
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: replyCategory,
                actions: [
                    UNTextInputNotificationAction(
                        identifier: replyAction, title: "Reply", options: [.authenticationRequired],
                        textInputButtonTitle: "Send", textInputPlaceholder: "Message")
                ],
                intentIdentifiers: [])
        ])
    }

    fileprivate static func answer(key: String, text: String) async {
        if let reply, await reply(key, text) { return }
        // The words are not lost: they stand in the notice.
        let content = UNMutableNotificationContent()
        content.title = "Reply not sent"
        content.body = "Open iDroid and answer there. You wrote: \(text)"
        content.sound = .default
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "idroid.unsent.\(key)", content: content, trigger: nil))
    }
}

private final class IDroidNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    private struct Done: @unchecked Sendable {
        let call: () -> Void
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let done = Done(call: completionHandler)
        let key = response.notification.request.identifier
        let typed = (response as? UNTextInputNotificationResponse)?.userText
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let isReply = response.actionIdentifier == IDroidOnline.replyAction
        Task { @MainActor in
            if isReply, let typed, !typed.isEmpty {
                await IDroidOnline.answer(key: key, text: String(typed.prefix(4_000)))
            }
            done.call()
        }
    }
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
                        : "Get Android notifications and calls while you use other apps, and reply to messages. Uses more battery.")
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

/// Below "Keep Android online", while it is on.
struct IDroidLimitAppsRow: View {
    nonisolated static let key = "idroid.limitApps"
    @AppStorage(IDroidOnline.key) private var online = false
    @AppStorage(Self.key) private var on = true
    var padded = true

    var body: some View {
        if online {
            Toggle(isOn: $on) {
                HStack(spacing: 12) {
                    IconTile(symbol: "moon.zzz.fill")
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "Only chat apps in the background")
                        Text(verbatim: "WhatsApp and Telegram stay on. Other apps rest until you open them, and their notifications may be late.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, padded ? 16 : 0)
            .padding(.vertical, padded ? 10 : 2)
        }
    }
}
