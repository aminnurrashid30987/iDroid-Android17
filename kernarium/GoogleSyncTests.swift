// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import AndariumCore

struct GoogleSyncTests {
    @Test func givesTheContactsAndCalendarsToGooglesSync() {
        let command = GoogleSync.grantCommand
        #expect(command.contains("pm grant com.google.android.syncadapters.contacts android.permission.WRITE_CONTACTS"))
        #expect(command.contains("pm grant com.google.android.syncadapters.calendar android.permission.WRITE_CALENDAR"))
        #expect(command.contains("pm grant com.google.android.gms android.permission.READ_CONTACTS"))
        #expect(command.hasSuffix("\ntrue"))
    }

    @Test func onlyToAppsThatAreThere() {
        let lines = GoogleSync.grantCommand.split(separator: "\n").dropLast()
        #expect(lines.count == GoogleSync.grants.count)
        for line in lines { #expect(line.hasPrefix("if pm path com.google.android.")) }
    }
}
