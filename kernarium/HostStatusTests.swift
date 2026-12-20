// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import AndariumCore

@Suite struct HostNetworkTests {
    @Test func namesTheRadio() {
        #expect(HostNetwork.cellular("CTRadioAccessTechnologyNR").icon == "5G")
        #expect(HostNetwork.cellular("CTRadioAccessTechnologyNRNSA").icon == "5G")
        #expect(HostNetwork.cellular("CTRadioAccessTechnologyLTE").icon == "4G")
        #expect(HostNetwork.cellular("CTRadioAccessTechnologyHSDPA").icon == "3G")
        #expect(HostNetwork.cellular("CTRadioAccessTechnologyWCDMA").icon == "3G")
        #expect(HostNetwork.cellular("CTRadioAccessTechnologyEdge").icon == "2G")
        #expect(HostNetwork.cellular(nil).icon == "data")
        #expect(HostNetwork.wifi.icon == "none")
        #expect(HostNetwork.none.icon == "none")
    }

    @Test func looksTheSameOnlyWhereAndroidShowsTheSame() {
        let fast = HostNetwork.cellular("CTRadioAccessTechnologyNR")
        #expect(fast.looksLike(.cellular("CTRadioAccessTechnologyNRNSA")))
        #expect(!fast.looksLike(.cellular("CTRadioAccessTechnologyLTE")))
        #expect(!HostNetwork.wifi.looksLike(.none))
        #expect(HostNetwork.wifi.looksLike(.wifi))
    }

    @Test func onlyMobileDataIsMetered() {
        #expect(HostNetwork.cellular(nil).command.contains("VirtWifi true"))
        #expect(!HostNetwork.wifi.command.contains("VirtWifi true"))
        #expect(!HostNetwork.none.command.contains("VirtWifi true"))
    }
}

@Suite struct BatteryEstimateTests {
    @Test func aStepTellsThePercentAndTheSpeed() {
        var battery = BatteryEstimate()
        let first = battery.read(reported: 50, exact: nil, power: .discharging, now: 0)
        let crossed = battery.read(reported: 45, exact: nil, power: .discharging, now: 1_000)
        let held = battery.read(reported: 45, exact: nil, power: .discharging, now: 1_250)
        let again = battery.read(reported: 40, exact: nil, power: .discharging, now: 2_000)
        let later = battery.read(reported: 40, exact: nil, power: .discharging, now: 2_450)
        let late = battery.read(reported: 40, exact: nil, power: .discharging, now: 9_000)
        #expect(first == 50)
        #expect(crossed == 47)
        #expect(held == 46)
        #expect(again == 42)
        #expect(later == 40)
        #expect(late == 38)
    }

    @Test func chargingGoesUp() {
        var battery = BatteryEstimate()
        _ = battery.read(reported: 50, exact: nil, power: .charging, now: 0)
        let crossed = battery.read(reported: 55, exact: nil, power: .charging, now: 500)
        let next = battery.read(reported: 60, exact: nil, power: .charging, now: 1_000)
        let later = battery.read(reported: 60, exact: nil, power: .charging, now: 1_250)
        #expect(crossed == 53)
        #expect(next == 58)
        #expect(later == 60)
    }

    @Test func anotherDirectionKeepsWhatWasShown() {
        var battery = BatteryEstimate()
        _ = battery.read(reported: 50, exact: nil, power: .discharging, now: 0)
        _ = battery.read(reported: 45, exact: nil, power: .discharging, now: 100)
        let plugged = battery.read(reported: 45, exact: nil, power: .charging, now: 101)
        let muchLater = battery.read(reported: 70, exact: nil, power: .charging, now: 5_000)
        #expect(plugged == 47)
        #expect(muchLater == 70)
    }

    @Test func anExactSourceIsUsedOnlyWhenItIsFiner() {
        var battery = BatteryEstimate()
        _ = battery.read(reported: 50, exact: 50, power: .discharging, now: 0)
        let edge = battery.read(reported: 45, exact: 45, power: .discharging, now: 100)
        let fine = battery.read(reported: 45, exact: 46, power: .discharging, now: 200)
        let round = battery.read(reported: 45, exact: 45, power: .discharging, now: 300)
        let wrong = battery.read(reported: 45, exact: 80, power: .discharging, now: 400)
        #expect(edge == 47)
        #expect(fine == 46)
        #expect(round == 45)
        #expect(wrong == 45)
    }

    @Test func theShortcutsPercentIsTakenWhereItAgrees() {
        var battery = BatteryEstimate()
        let early = battery.match(43, now: 0)
        let middle = battery.read(reported: 45, exact: nil, power: .discharging, now: 0)
        let waits = battery.read(reported: 45, exact: nil, power: .discharging, now: 900)
        let taken = battery.match(47, now: 1_000)
        let matched = battery.read(reported: 45, exact: nil, power: .discharging, now: 1_001)
        let later = battery.read(reported: 45, exact: nil, power: .discharging, now: 1_500)
        let refused = battery.match(60, now: 1_600)
        #expect(!early)
        #expect(middle == 45)
        #expect(waits == 45)
        #expect(taken)
        #expect(matched == 47)
        #expect(later == 45)
        #expect(!refused)
    }

    @Test func preciseReadingsAndTheEndsStand() {
        var battery = BatteryEstimate()
        let precise = battery.read(reported: 83, exact: nil, power: .discharging, now: 0)
        let full = battery.read(reported: 100, exact: nil, power: .full, now: 10)
        let empty = battery.read(reported: 0, exact: nil, power: .discharging, now: 20)
        #expect(precise == 83)
        #expect(full == 100)
        #expect((0...2).contains(empty))
    }
}
