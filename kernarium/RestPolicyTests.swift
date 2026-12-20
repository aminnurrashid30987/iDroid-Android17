// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import AndariumCore

struct RestPolicyTests {
    private func reading(
        _ seconds: Double, frames: Double = 1, allowed: Bool = true, sooner: Bool = false
    ) -> RestPolicy.Reading {
        .init(allowed: allowed, secondsSinceInput: seconds, framesPerSecond: frames, saveSooner: sooner)
    }

    private func resting() -> RestPolicy {
        var policy = RestPolicy()
        for second in 0..<RestPolicy.stillReadings { _ = policy.read(reading(20 + Double(second))) }
        return policy
    }

    @Test func restsOnlyAfterAStillScreenWithoutTouches() {
        var policy = RestPolicy()
        for second in 0..<15 { #expect(!policy.read(reading(Double(second)))) }
        for second in 15..<18 { #expect(!policy.read(reading(Double(second)))) }
        #expect(policy.read(reading(18)))
    }

    @Test func aTouchEndsIt() {
        var policy = resting()
        #expect(policy.isResting)
        #expect(!policy.read(reading(0)))
    }

    @Test func aVideoNeverRestsAndEndsARest() {
        var policy = RestPolicy()
        for second in 15..<60 { #expect(!policy.read(reading(Double(second), frames: 30))) }
        policy = resting()
        #expect(policy.read(reading(40, frames: 12)))
        #expect(!policy.read(reading(41, frames: 30)))
    }

    @Test func soundOrLeavingEndsIt() {
        var policy = resting()
        #expect(!policy.read(reading(60, allowed: false)))
    }

    @Test func aWarmDeviceRestsSooner() {
        var policy = RestPolicy()
        for second in 5..<8 { #expect(!policy.read(reading(Double(second), sooner: true))) }
        #expect(policy.read(reading(8, sooner: true)))
    }

    @Test func aQuietLogIsAskedRarely() {
        var wait = NotificationWait()
        for expected in [40, 80, 160, 240, 240] {
            wait.answered(timedOut: true, foundNew: false, rings: false)
            #expect(wait.seconds == expected)
        }
        wait.answered(timedOut: false, foundNew: true, rings: false)
        #expect(wait.seconds == 20)
    }

    @Test func aRingingCallIsWatchedClosely() {
        var wait = NotificationWait()
        wait.answered(timedOut: true, foundNew: false, rings: true)
        #expect(wait.seconds == 20)
    }

    @Test func aLogThatMissesOneIsNotTrustedAgain() {
        var wait = NotificationWait()
        wait.answered(timedOut: true, foundNew: true, rings: false)
        wait.answered(timedOut: true, foundNew: false, rings: false)
        #expect(wait.seconds == 20)
    }
}
