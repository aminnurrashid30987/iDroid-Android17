// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation
import Testing
@testable import AndariumCore

struct AndroidHelperTests {
    private let key = "0|com.whatsapp|7|null|10236"

    @Test func wordsAreNeverPartOfTheCommand() {
        let command = AndroidHelper.replyCommand(key: key, text: "ok'; reboot; $(id) \"\n")
        #expect(!command.contains("reboot") && !command.contains("$") && !command.contains("'") && !command.contains("\n"))
        #expect(command.contains(Data(key.utf8).base64EncodedString()))
    }

    @Test func readsTheKeysAfterAList() {
        let output = """
            1734660000.123
                android.text=String (Broadcast completed: data="idroid:keys,AAAA")
            Broadcasting: Intent { act=com.idroid.helper.LIST flg=0x400000 cmp=com.idroid.helper/.Commands }
            Broadcast completed: result=0, data="idroid:keys,\(Data(key.utf8).base64EncodedString())"
            """
        #expect(AndroidHelper.replyable(in: output) == [key])
        #expect(AndroidNotificationList.parse(output)?.notifications.isEmpty == true)
        #expect(AndroidHelper.replyable(in: "Broadcast completed: result=0, data=\"idroid:keys\"").isEmpty)
        #expect(AndroidHelper.replyable(in: "Broadcast completed: result=0").isEmpty)
    }

    @Test func readsWhatCameOfAReply() {
        #expect(AndroidHelper.parseReply("x\nBroadcast completed: result=0, data=\"idroid:sent\"\n") == .sent)
        #expect(AndroidHelper.parseReply("Broadcast completed: result=0, data=\"idroid:gone\"") == .refused)
        #expect(AndroidHelper.parseReply("Broadcast completed: result=0") == .notReady)
        #expect(AndroidHelper.parseReply("") == .notReady)
    }

    private func line(_ words: String) -> String {
        "--------- beginning of main\n     1734660000.123  5388  5388 I IDROIDHOST: \(Data(words.utf8).base64EncodedString())\n"
    }

    @Test func aCallAndAMessageGoToTheHost() throws {
        let call = try #require(AndroidHelper.phoneRequest(in: line("tel\n+60 12-345 6789\n")))
        #expect(call.url.absoluteString == "tel:+60123456789" && call.time == "1734660000.123")
        let message = try #require(AndroidHelper.phoneRequest(in: line("sms\n0123456789\nJom & makan?")))
        #expect(message.url.absoluteString == "sms:0123456789&body=Jom%20%26%20makan%3F")
    }

    @Test func nothingButANumberIsCalled() {
        for words in ["tel\n*21*0123456789#\n", "tel\n\n", "https\n123456\n", "tel\n12?x=1\n", "tel"] {
            #expect(AndroidHelper.phoneRequest(in: line(words)) == nil)
        }
        #expect(AndroidHelper.phoneRequest(in: "--------- beginning of main\n") == nil)
        #expect(AndroidHelper.phoneCommand(since: "1'; reboot; '", wait: 5) == nil)
    }

    @Test func showsTheDevicesOwnCall() {
        #expect(AndroidHelper.callCommand(.ringing).hasSuffix("-a com.idroid.helper.CALL --es state ringing"))
        #expect(AndroidHelper.tookCall("Broadcast completed: result=0, data=\"idroid:call\""))
        #expect(!AndroidHelper.tookCall("Broadcast completed: result=0"))
    }
}
