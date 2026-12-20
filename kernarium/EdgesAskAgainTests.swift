// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import AndariumCore

struct EdgesAskAgainTests {
    private func again(_ rig: LinkRig, _ ticket: EdgesLink.Ticket, _ reply: EdgesLink.Reply) -> EdgesLink.Ticket? {
        rig.link.askAgain(ticket, after: reply, makeID: { "000000ff" })
    }

    @Test func aLateAnswerKeepsTheWholeScreen() throws {
        let rig = LinkRig()
        let first = try #require(rig.up())
        rig.finish(first, LinkRig.answer(first))
        let check = try #require(rig.trigger(LinkRig.housing))
        let next = try #require(again(rig, check, LinkRig.timeout(check, pending: false)))
        #expect(next.request.id != check.request.id && next.request.payload == check.request.payload)
        #expect(rig.link.outcome == .told && rig.link.covered(LinkRig.housing))
        // The first question's answer is no answer any more, and the second's is.
        rig.finish(check, LinkRig.answer(check))
        #expect(rig.link.sending == next)
        rig.finish(next, LinkRig.answer(next))
        #expect(rig.link.outcome == .told && rig.link.covered(LinkRig.housing))
    }

    @Test func anAnswerIsNotAskedAgain() throws {
        let rig = LinkRig()
        let ticket = try #require(rig.up())
        let answered = again(rig, ticket, LinkRig.answer(ticket))
        let refused = again(rig, ticket, LinkRig.answer(ticket, .refused(.range)))
        #expect(answered == nil && refused == nil && rig.link.sending == ticket)
    }

    @Test func aTriggerOrAnEndTakesItsPlace() throws {
        let rig = LinkRig()
        let ticket = try #require(rig.up())
        rig.trigger(LinkRig.corners)
        let overtaken = again(rig, ticket, .unreachable)
        #expect(overtaken == nil)
        rig.link.androidGoingDown()
        let ended = again(rig, ticket, .unreachable)
        #expect(ended == nil)
    }

    @Test func aFailureIsAFailureWhenItIsNotAskedAgain() throws {
        let rig = LinkRig()
        let ticket = try #require(rig.up())
        let next = try #require(again(rig, ticket, .unreachable))
        rig.finish(next, .unreachable)
        #expect(rig.link.outcome == .failed)
    }

    @Test func aFailedCheckLeavesTheWholeScreen() throws {
        let rig = LinkRig()
        let first = try #require(rig.up())
        rig.finish(first, LinkRig.answer(first))
        let check = try #require(rig.trigger(LinkRig.housing))
        let stands = rig.link.letStand(check, after: .unreachable)
        #expect(stands && rig.link.sending == nil && rig.link.outcome == .told && rig.link.covered(LinkRig.housing))
        // And the next check is sent as any other.
        #expect(rig.trigger(LinkRig.housing) != nil)
    }

    @Test func nothingStandsThatWasNeverThere() throws {
        let rig = LinkRig()
        let ticket = try #require(rig.up())
        let stands = rig.link.letStand(ticket, after: .unreachable)
        #expect(!stands && rig.link.sending == ticket)
    }
}
