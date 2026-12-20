// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Which of the person's Android apps Android's own compiler should go through. An app that was never compiled is
/// translated again at every use, which costs power; Android compiles by itself only on an idle, charging phone,
/// which iDroid hardly ever is.
public struct AppTuneUp: Equatable, Sendable {
    /// What was compiled: the version, and when, in seconds.
    public struct Done: Equatable, Codable, Sendable {
        public var version: String
        public var at: Double

        public init(version: String, at: Double) {
            self.version = version
            self.at = at
        }
    }

    /// Android learns which parts of an app are used, so the same version is compiled again after this time.
    public static let again = 3.0 * 24 * 3_600
    /// Without a touch, in seconds, before the next app is taken.
    public static let untouched = 15.0
    /// The screen is kept on for it no longer than this in one charge.
    public static let screenBound = 900.0

    private static let google = ["com.android.vending", "com.google.android.gms"]
    public static let listCommand = "pm list packages -3 --show-versioncode; "
        + google.map { "pm list packages --show-versioncode \($0)" }.joined(separator: "; ")

    /// `package:com.whatsapp versionCode:261234`, one to a line.
    public static func parse(_ text: String) -> [(package: String, version: String)] {
        var seen = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let words = line.split(separator: " ")
            guard words.count >= 2, words[0].hasPrefix("package:"), words[1].hasPrefix("versionCode:") else { return nil }
            let package = String(words[0].dropFirst("package:".count))
            let version = String(words[1].dropFirst("versionCode:".count))
            guard isPackage(package), !version.isEmpty, seen.insert(package).inserted else { return nil }
            return (package, version)
        }
    }

    /// The apps that are due, the chat apps first.
    public static func due(
        _ apps: [(package: String, version: String)], done: [String: Done], now: Double
    ) -> [(package: String, version: String)] {
        let due = apps.filter { app in
            guard let last = done[app.package], last.version == app.version else { return true }
            return now - last.at >= again || now < last.at
        }
        return due.filter { BackgroundApps.kept.contains($0.package) }
            + due.filter { !BackgroundApps.kept.contains($0.package) }
    }

    public static func command(_ package: String) -> String? {
        isPackage(package) ? "pm compile -m speed-profile \(package)" : nil
    }

    private static func isPackage(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.allSatisfy {
            (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) || $0 == 46 || $0 == 95
        }
    }
}
