// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// One notification Android shows, as `dumpsys notification` prints it. Its
/// words are the guest's: they are shown, and never put in a command.
public struct AndroidNotification: Equatable, Sendable {
    public var key: String
    public var package: String
    public var importance = 3
    public var category: String?
    public var flags: Set<String> = []
    /// `android.callType`: 1 incoming, 2 ongoing, 3 screening.
    public var callType: Int?
    public var title: String?
    public var text: String?

    public init(key: String, package: String) {
        self.key = key
        self.package = package
    }

    /// A call that rings. One that goes on is not.
    public var isIncomingCall: Bool {
        if let callType { return callType == 1 || callType == 3 }
        return category == "call"
    }

    /// Whether iOS should show it: a call that rings, or a notification with
    /// words that Android itself would make a sound for and that does not stay
    /// up by itself (a download, a player, a service).
    public var isWorthTelling: Bool {
        if package == "android" || package == "com.android.systemui" { return false }
        if isIncomingCall { return true }
        if title == nil && text == nil { return false }
        if importance < 3 || category == "call" { return false }
        if category == "transport" || category == "service" || category == "progress" { return false }
        return flags.isDisjoint(with: ["ONGOING_EVENT", "FOREGROUND_SERVICE", "GROUP_SUMMARY", "NO_CLEAR"])
    }
}

public enum AndroidNotificationList {
    /// The time in the guest, then every notification's record and the lines
    /// of it that are read here. With `since` (a time an earlier answer gave)
    /// it first waits, up to `wait` seconds, for Android to post or remove one: the
    /// events log says so at once, and nothing is missed between two commands
    /// because each time is taken before its list.
    public static func command(since: String?, wait: Int = 20) -> String {
        var command = ""
        if let since, isTime(since) {
            command = "timeout \(wait) logcat -b events -T '\(since)' -m 1 -s notification_enqueue notification_canceled >/dev/null 2>&1; "
        }
        return command + "date +%s.%N | cut -c1-14; dumpsys notification --noredact"
            + " | grep -E 'NotificationRecord\\(|^ +android\\.(title|text|callType)='"
    }

    /// "1734660000.123": what may be put in a command.
    static func isTime(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 2 && parts.allSatisfy { !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }
    }

    /// What the command printed: the time, and the notifications by key. A
    /// key that is listed twice (posted and waiting) counts once. Nil when
    /// the answer does not begin with a time.
    public static func parse(_ output: String) -> (time: String, notifications: [AndroidNotification])? {
        var lines = output.split(whereSeparator: \.isNewline).makeIterator()
        guard let time = lines.next().map({ $0.trimmingCharacters(in: .whitespaces) }), isTime(time) else { return nil }
        var found: [AndroidNotification] = []
        while let line = lines.next() {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.contains("NotificationRecord(") {
                if let record = record(line) { found.append(record) }
            } else if !found.isEmpty, let (name, value) = extra(line) {
                let last = found.count - 1
                switch name {
                case "android.title": found[last].title = value
                case "android.text": found[last].text = value
                case "android.callType": found[last].callType = Int(value)
                default: break
                }
            }
        }
        var seen: Set<String> = []
        return (time, found.filter { seen.insert($0.key).inserted })
    }

    private static func record(_ line: String) -> AndroidNotification? {
        guard let package = between(line, " pkg=", " "), let key = between(line, " key=", ": Notification(") else { return nil }
        var record = AndroidNotification(key: key, package: package)
        // After the key: a tag is the app's own text and could hold any word.
        let rest = line.range(of: ": Notification(").map { String(line[$0.upperBound...]) } ?? ""
        if let importance = between(line, " importance=", " ").flatMap({ Int($0) }) { record.importance = importance }
        record.category = between(rest, "category=", " ")?.trimmingCharacters(in: CharacterSet(charactersIn: ")"))
        record.flags = Set((between(rest, "flags=", " ") ?? "").split(separator: "|").map(String.init))
        return record
    }

    /// "android.title=String (Hello)".
    private static func extra(_ line: String) -> (String, String)? {
        guard let equals = line.firstIndex(of: "="), let open = line.range(of: " ("), open.lowerBound > equals else { return nil }
        var value = String(line[open.upperBound...])
        // A text of several lines ends on a later one: only its first is here.
        if value.hasSuffix(")") { value.removeLast() }
        value = value.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : (String(line[..<equals]), value)
    }

    private static func between(_ text: String, _ start: String, _ end: String) -> String? {
        guard let from = text.range(of: start) else { return nil }
        let rest = text[from.upperBound...]
        let to = rest.range(of: end)?.lowerBound ?? rest.endIndex
        return to == rest.startIndex ? nil : String(rest[..<to])
    }
}
