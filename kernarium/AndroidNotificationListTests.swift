// SPDX-License-Identifier: GPL-2.0-or-later

import Testing
@testable import AndariumCore

struct AndroidNotificationListTests {
    private static let dump = """
        1734660000.123
            NotificationRecord(0x0a1b2c3d: pkg=org.telegram.messenger user=UserHandle{0} id=1 tag=null importance=4 key=0|org.telegram.messenger|1|null|10123: Notification(channel=msg shortcut=null contentView=null vibrate=null sound=null defaults=0 flags=AUTO_CANCEL|SHOW_LIGHTS color=0xff11acfa category=msg vis=PRIVATE))
                  android.title=String (Ali)
                  android.text=SpannableString (Jom makan (kat kedai)
            NotificationRecord(0x0b1b2c3d: pkg=com.whatsapp user=UserHandle{0} id=23 tag=a b importance=4 key=0|com.whatsapp|23|a b|10124: Notification(channel=voip flags=ONGOING_EVENT|NO_CLEAR color=0x0 category=call actions=2 vis=PUBLIC))
                  android.title=String (Siti)
                  android.callType=Integer (1)
            NotificationRecord(0x0c1b2c3d: pkg=com.brave.browser user=UserHandle{0} id=5 tag=null importance=2 key=0|com.brave.browser|5|null|10125: Notification(channel=dl flags=ONGOING_EVENT color=0x0 category=progress vis=PRIVATE))
                  android.title=String (file.zip)
            NotificationRecord(0x0a1b2c3d: pkg=org.telegram.messenger user=UserHandle{0} id=1 tag=null importance=4 key=0|org.telegram.messenger|1|null|10123: Notification(channel=msg flags=AUTO_CANCEL color=0x0 vis=PRIVATE))
        """

    @Test func readsMessagesAndCalls() throws {
        let answer = try #require(AndroidNotificationList.parse(Self.dump))
        #expect(answer.time == "1734660000.123")
        #expect(answer.notifications.map(\.package) == ["org.telegram.messenger", "com.whatsapp", "com.brave.browser"])
        let message = answer.notifications[0]
        #expect(message.title == "Ali")
        #expect(message.text == "Jom makan (kat kedai")
        #expect(message.flags == ["AUTO_CANCEL", "SHOW_LIGHTS"])
        #expect(message.isWorthTelling && !message.isIncomingCall)
        let call = answer.notifications[1]
        #expect(call.key == "0|com.whatsapp|23|a b|10124")
        #expect(call.isWorthTelling && call.isIncomingCall)
        #expect(!answer.notifications[2].isWorthTelling)
    }

    @Test func aCallThatGoesOnIsNotTold() {
        var call = AndroidNotification(key: "k", package: "com.whatsapp")
        call.category = "call"
        call.title = "Siti"
        call.callType = 2
        #expect(!call.isWorthTelling)
    }

    @Test func onlyATimeGoesIntoTheCommand() {
        #expect(AndroidNotificationList.command(since: "1734660000.123").contains("-T '1734660000.123'"))
        #expect(!AndroidNotificationList.command(since: "1'; reboot; '").contains("reboot"))
        #expect(!AndroidNotificationList.command(since: nil).contains("logcat"))
        #expect(AndroidNotificationList.parse("error: closed") == nil)
    }
}
