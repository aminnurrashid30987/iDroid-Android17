// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Google's sync of contacts and calendars needs Android's permissions, which a phone gives Google's apps when it is
/// made. The GApps module adds them later, so iDroid gives them at each start, to the apps that are there.
public enum GoogleSync {
    static let grants: [(package: String, permissions: [String])] = [
        ("com.google.android.syncadapters.contacts", ["READ_CONTACTS", "WRITE_CONTACTS", "GET_ACCOUNTS"]),
        ("com.google.android.syncadapters.calendar", ["READ_CALENDAR", "WRITE_CALENDAR", "GET_ACCOUNTS"]),
        ("com.google.android.gms", [
            "READ_CONTACTS", "WRITE_CONTACTS", "GET_ACCOUNTS", "READ_CALENDAR", "WRITE_CALENDAR",
            "POST_NOTIFICATIONS",
        ]),
        ("com.google.android.gsf", ["READ_CONTACTS", "WRITE_CONTACTS", "GET_ACCOUNTS"]),
    ]

    /// Prints one line per app it found. A permission an app does not ask for is passed over.
    public static let grantCommand: String = grants.map { app in
        let each = app.permissions.map { "pm grant \(app.package) android.permission.\($0) 2>/dev/null" }
            .joined(separator: "; ")
        return "if pm path \(app.package) >/dev/null 2>&1; then \(each); echo granted \(app.package); fi"
    }.joined(separator: "\n") + "\ntrue"
}
