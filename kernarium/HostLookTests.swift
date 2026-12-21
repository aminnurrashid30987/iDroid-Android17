// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import AndariumCore

struct HostLookTests {
    @Test func theFirstLookTellsBoth() {
        #expect(HostLook(dark: true, lowPower: false).command(after: nil)
            == "cmd uimode night yes >/dev/null; settings put global low_power 0")
    }

    @Test func onlyAChangeIsTold() {
        let light = HostLook(dark: false, lowPower: false)
        #expect(light.command(after: light) == nil)
        #expect(HostLook(dark: false, lowPower: true).command(after: light) == "settings put global low_power 1")
        #expect(HostLook(dark: true, lowPower: false).command(after: light) == "cmd uimode night yes >/dev/null")
    }
}
