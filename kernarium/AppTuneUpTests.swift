// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import AndariumCore

struct AppTuneUpTests {
    @Test func readsAndroidsList() {
        let apps = AppTuneUp.parse("""
            package:com.example.one versionCode:12
            package:com.whatsapp versionCode:261234
            package:com.example.one versionCode:12
            package:bad;name versionCode:1
            Error: something
            """)
        #expect(apps.map(\.package) == ["com.example.one", "com.whatsapp"])
        #expect(apps.map(\.version) == ["12", "261234"])
    }

    @Test func takesWhatIsNewOrOldAndTheChatAppsFirst() {
        let apps = [("a.b", "1"), ("c.d", "2"), ("e.f", "3"), ("com.whatsapp", "4")].map { (package: $0.0, version: $0.1) }
        let done = ["a.b": AppTuneUp.Done(version: "1", at: 1_000), "c.d": .init(version: "1", at: 1_000)]
        #expect(AppTuneUp.due(apps, done: done, now: 2_000).map(\.package) == ["com.whatsapp", "c.d", "e.f"])
        #expect(AppTuneUp.due(apps, done: done, now: 1_000 + AppTuneUp.again).count == 4)
    }

    @Test func onlyAPackageNameBecomesACommand() {
        #expect(AppTuneUp.command("com.example.one") == "pm compile -m speed-profile com.example.one")
        #expect(AppTuneUp.command("a; reboot") == nil)
        #expect(AppTuneUp.command("") == nil)
    }
}
