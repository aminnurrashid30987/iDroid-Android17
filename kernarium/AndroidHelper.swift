// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// A call of this device itself, as Android is to show it.
public enum HostCall: String, Equatable, Sendable {
    case none, ringing, talking
}

/// The small app in Android that hands a reply typed on iOS to the app it is
/// for (`helper/`). iDroid talks to it with `am broadcast`, whose output
/// carries the answer; words go as base64, so none of them can be a command.
public enum AndroidHelper {
    public enum Answer: Equatable, Sendable {
        case sent
        /// Android is not ready: the helper is missing, or not connected yet.
        case notReady
        /// The notification is gone, takes no reply, or its app refused.
        case refused
    }

    static let package = "com.idroid.helper"

    /// Installs `apk` (base64) unless `version` is there, and gives it
    /// Android's notification access unless it has it.
    public static func installCommand(apk: String, version: Int) -> String {
        "f=/data/local/tmp/idroid-helper.apk; "
            + "if ! dumpsys package \(package) | grep -q 'versionCode=\(version) '; then "
            + "echo \(apk) | base64 -d > $f && pm install -r $f >/dev/null; rm -f $f; fi; "
            + "settings get secure enabled_notification_listeners | grep -q \(package)/ "
            + "|| { cmd notification allow_listener \(package)/\(package).Listener; sleep 2; }; "
            + "settings get secure enabled_notification_listeners | grep -q \(package)/ "
            + "&& dumpsys package \(package) | grep -q 'versionCode=\(version) '"
    }

    /// Prints the keys of the notifications that take a reply.
    public static let listCommand = "am broadcast -n \(package)/.Commands -a \(package).LIST"

    public static func replyCommand(key: String, text: String) -> String {
        "am broadcast -n \(package)/.Commands -a \(package).REPLY --es key \(coded(key)) --es text \(coded(text))"
    }

    /// Shows this device's own call in Android's status bar, or takes it away.
    public static func callCommand(_ call: HostCall) -> String {
        "pm grant \(package) android.permission.POST_NOTIFICATIONS; "
            + "am broadcast -n \(package)/.Commands -a \(package).CALL --es state \(call.rawValue)"
    }

    public static func tookCall(_ output: String) -> Bool { answer(in: output) == "call" }

    /// The keys `listCommand` printed, empty without the helper.
    public static func replyable(in output: String) -> Set<String> {
        guard let answer = answer(in: output), answer.hasPrefix("keys") else { return [] }
        return Set(answer.split(separator: ",").dropFirst().compactMap { part in
            Data(base64Encoded: String(part)).map { String(decoding: $0, as: UTF8.self) }
        })
    }

    public static func parseReply(_ output: String) -> Answer {
        switch answer(in: output) {
        case "sent": .sent
        case "gone", "noreply", "failed": .refused
        default: .notReady
        }
    }

    /// A call or a text message an app in Android wants to make.
    public struct PhoneRequest: Equatable, Sendable {
        /// When Android logged it, for the next wait.
        public var time: String
        /// `tel:` or `sms:`, made here from a checked number.
        public var url: URL
    }

    /// Waits up to `wait` seconds for the next request after `since`.
    public static func phoneCommand(since: String, wait: Int) -> String? {
        guard AndroidNotificationList.isTime(since) else { return nil }
        return "timeout \(wait) logcat -b main -v epoch -T '\(since)' -m 1 -s IDROIDHOST:I"
    }

    /// The request in what `phoneCommand` printed. A number is digits, and a
    /// `+` before them: codes that change a SIM's settings (`*`, `#`) are none.
    public static func phoneRequest(in output: String) -> PhoneRequest? {
        for line in output.split(whereSeparator: \.isNewline) {
            guard let mark = line.range(of: " IDROIDHOST: "),
                  let time = line.split(separator: " ", omittingEmptySubsequences: true).first.map(String.init),
                  AndroidNotificationList.isTime(time),
                  let data = Data(base64Encoded: line[mark.upperBound...].trimmingCharacters(in: .whitespaces))
            else { continue }
            let parts = String(decoding: data, as: UTF8.self)
                .split(separator: "\n", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, parts[0] == "tel" || parts[0] == "sms" else { continue }
            let number = parts[1].filter { !" -().\u{00A0}".contains($0) }
            let digits = number.hasPrefix("+") ? number.dropFirst() : number[...]
            guard (2...20).contains(digits.count), digits.utf8.allSatisfy({ (48...57).contains($0) }) else { continue }
            var address = "\(parts[0]):\(number)"
            if parts[0] == "sms", !parts[2].isEmpty,
               let body = parts[2].addingPercentEncoding(withAllowedCharacters: .alphanumerics) {
                address += "&body=\(body)"
            }
            guard let url = URL(string: address) else { continue }
            return PhoneRequest(time: time, url: url)
        }
        return nil
    }

    private static func coded(_ words: String) -> String {
        Data(words.utf8).base64EncodedString()
    }

    /// `Broadcast completed: result=0, data="idroid:..."`. Only a line of that
    /// form counts: a notification's own words stand in the same output.
    private static func answer(in output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline).reversed() where line.hasPrefix("Broadcast completed:") {
            guard let start = line.range(of: "data=\"idroid:"), line.hasSuffix("\"") else { return nil }
            return String(line[start.upperBound...].dropLast())
        }
        return nil
    }
}
