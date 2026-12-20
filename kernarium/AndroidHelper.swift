// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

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
