// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import Testing
@testable import AndariumCore

struct WholeScreenHoldTests {
    private func phone(
        _ size: CGSize = CGSize(width: 402, height: 874), top: CGFloat = 62, bottom: CGFloat = 34,
        fills: Bool = true, settled: Bool = true, device: ScreenReading.Device = .phone
    ) -> ScreenReading {
        let window = CGRect(origin: .zero, size: size)
        return ScreenReading(
            device: device, window: window,
            safeArea: CGRect(x: 0, y: top, width: size.width, height: size.height - top - bottom),
            corners: .uniform(62), cornersWindow: settled ? size : .zero, model: "iPhone17,1", fillsScreen: fills)
    }

    @Test func aPhoneKeepsTheWholeScreenUnderThatOptionOnly() {
        #expect(WholeScreenHold.holds(phone(), area: .whole, recovery: false))
        #expect(!WholeScreenHold.holds(phone(), area: .whole, recovery: true))
        #expect(!WholeScreenHold.holds(phone(), area: .bottom, recovery: false))
        #expect(!WholeScreenHold.holds(phone(), area: .safeArea, recovery: false))
        #expect(!WholeScreenHold.holds(phone(device: .pad), area: .whole, recovery: false))
        #expect(!WholeScreenHold.holds(nil, area: .whole, recovery: false))
    }

    @Test func whatIOSReportsWhileThePhoneLocksIsPutAside() {
        let held = phone()
        let passing: [ScreenReading?] = [
            nil, phone(fills: false), phone(settled: false), phone(top: 0, bottom: 0), phone(top: 62, bottom: 0),
            phone(CGSize(width: 874, height: 402)), phone(top: 100),
        ]
        for reading in passing { #expect(WholeScreenHold.keeps(held, over: reading, inSession: true)) }
    }

    @Test func anotherWholeScreenIsTaken() {
        let zoomed = phone(CGSize(width: 320, height: 696))
        #expect(!WholeScreenHold.keeps(phone(), over: zoomed, inSession: true))
    }

    @Test func homeFollowsEveryReading() {
        #expect(!WholeScreenHold.keeps(phone(), over: phone(fills: false), inSession: false))
        #expect(!WholeScreenHold.keeps(nil, over: phone(), inSession: true))
        #expect(!WholeScreenHold.keeps(phone(device: .pad), over: phone(fills: false, device: .pad), inSession: true))
    }

    @Test func theHeldScreenGivesAndroidEveryEdge() throws {
        let need = try #require(GuestEdges.need(for: phone(), bottomDeferred: true, area: .whole, pixelsPerPoint: 3))
        #expect(need.layout?.guest == CGRect(x: 0, y: 0, width: 402, height: 874))
    }
}
