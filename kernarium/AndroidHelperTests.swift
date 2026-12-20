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
}
