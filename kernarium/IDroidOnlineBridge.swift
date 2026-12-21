// SPDX-License-Identifier: GPL-2.0-or-later

import AVFAudio
import AndariumCore
import UIKit
import UserNotifications

/// What "Keep Android online" does while a guest runs: it keeps iOS from
/// suspending iDroid behind other apps (a silent sound that mixes with
/// theirs), and shows Android's new notifications as iOS ones.
@MainActor
final class IDroidOnlineBridge {
    static let shared = IDroidOnlineBridge()

    private weak var runtime: LiveRuntime?
    private var tasks: [Task<Void, Never>] = []
    private var observers: [NSObjectProtocol] = []
    private var player: AVAudioPlayer?
    private var grace = UIBackgroundTaskIdentifier.invalid
    private var wasBehind = false
    /// What was last told of each notification Android shows, or nil before
    /// the first list behind the screen: what is in that one is not new.
    private var known: [String: String]?
    private static let sleepNotice = "idroid.asleep"
    /// What was last replied to each notification: the app shows it again in
    /// the same notification, which is not news.
    private var replied: [String: String] = [:]

    /// Android has booted.
    func start(_ runtime: LiveRuntime) {
        stop()
        self.runtime = runtime
        IDroidOnline.reply = { [weak self] key, text in await self?.reply(key, text) ?? false }
        tasks = [
            Task { [weak self] in
                while !Task.isCancelled {
                    self?.tick()
                    try? await Task.sleep(for: .seconds(1))
                }
            },
            Task { [weak self] in await self?.holdAwake() },
            Task { [weak self] in await self?.watch() },
            Task { [weak self] in await self?.servePhone() },
            Task { [weak self] in await self?.limitApps() },
            Task { [weak self] in await self?.allowGoogleSync() },
        ]
        func observe(_ name: Notification.Name, _ body: @escaping @MainActor (IDroidOnlineBridge) -> Void) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let self { body(self) }
                }
            })
        }
        // The runtime's own observers are older than these and ran first.
        observe(UIApplication.didEnterBackgroundNotification) { $0.tick() }
        observe(UIApplication.willEnterForegroundNotification) {
            IDroidOnline.suspended = false
            $0.wasBehind = false
            $0.tick()
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        }
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        player?.stop()
        player = nil
        endGrace()
        known = nil
        replied = [:]
        IDroidOnline.reply = nil
        wasBehind = false
        runtime = nil
        IDroidOnline.suspended = false
    }

    // MARK: iOS

    private func tick() {
        guard let pause = runtime?.pause else { return }
        // The device locks by itself as it does for any app, except while
        // Android plays a video or music in front.
        let media = pause.mediaState
        UIApplication.shared.isIdleTimerDisabled = pause.phase == .foreground
            && (media.session?.isPlaying == true && media.output.stream == .running || IDroidTuneUp.holdsScreen)
        // While Android's own media plays, its sound keeps iDroid running.
        if pause.isOnlineInSilence {
            if player?.isPlaying == true {
                endGrace()
            } else {
                beginGrace()
                playSilence()
            }
        } else {
            player?.stop()
            player = nil
            endGrace()
        }
        if pause.phase == .paused, wasBehind { tellAsleep() }
        wasBehind = pause.phase == .media && IDroidOnline.isWanted
    }

    private func playSilence() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: [.mixWithOthers])
            try session.setActive(true)
            let player = try AVAudioPlayer(data: Self.silence)
            player.numberOfLoops = -1
            guard player.play() else { return }
            self.player = player
        } catch {
            // A call or an alarm has the sound: asked again at the next tick.
            player = nil
        }
    }

    /// Ten seconds of nothing, 16 bits, one channel, 8 kHz.
    private static let silence: Data = {
        let bytes = UInt32(10 * 8_000 * 2)
        var data = Data("RIFF".utf8)
        func add<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        add(36 + bytes)
        data.append(Data("WAVEfmt ".utf8))
        add(UInt32(16))
        add(UInt16(1))
        add(UInt16(1))
        add(UInt32(8_000))
        add(UInt32(16_000))
        add(UInt16(2))
        add(UInt16(16))
        data.append(Data("data".utf8))
        add(bytes)
        data.append(Data(count: Int(bytes)))
        return data
    }()

    /// The time iOS gives an app without sound. At its end Android is paused,
    /// so that it is never frozen in the middle of a write.
    private func beginGrace() {
        guard grace == .invalid else { return }
        grace = UIApplication.shared.beginBackgroundTask(withName: "idroid.online") { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                IDroidOnline.suspended = true
                self.runtime?.pause.audioEvent(.interruptionBegan)
                self.tellAsleep()
                self.wasBehind = false
                self.endGrace()
            }
        }
    }

    private func endGrace() {
        guard grace != .invalid else { return }
        UIApplication.shared.endBackgroundTask(grace)
        grace = .invalid
    }

    private func tellAsleep() {
        let content = UNMutableNotificationContent()
        content.title = "Android is paused"
        content.body = "Open iDroid to get Android notifications again."
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: Self.sleepNotice, content: content, trigger: nil))
    }

    // MARK: Android

    /// Android sleeps by itself when its screen is off and no adb host is
    /// connected: one connection stays open.
    private func holdAwake() async {
        var dozeIsOff = false
        while !Task.isCancelled {
            if IDroidOnline.isOn, let runtime, runtime.pause.guestCanBeAsked {
                let operations = runtime.operations
                if !dozeIsOff {
                    let result = try? await operations.shell(BackgroundApps.allowSleepCommand, limit: .seconds(30))
                    dozeIsOff = result?.exitCode == 0
                }
                _ = try? await operations.shell("sleep 3000", limit: .seconds(3_100))
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// The app in Android that hands over replies (`AndroidHelper`).
    private func installHelper() async -> Bool {
        guard let runtime, runtime.pause.guestCanBeAsked else { return false }
        let command = AndroidHelper.installCommand(apk: IDroidHelperApk.base64, version: IDroidHelperApk.version)
        let result = try? await runtime.operations.shell(command, limit: .seconds(120))
        print("iDroid: helper \(result?.exitCode == 0 ? "ready" : "not installed")")
        return result?.exitCode == 0
    }

    /// Google's sync of contacts and calendars gets Android's permissions, once Android has settled.
    private func allowGoogleSync() async {
        for _ in 0..<3 {
            try? await Task.sleep(for: .seconds(45))
            guard let runtime, runtime.pause.guestCanBeAsked else { continue }
            let result = try? await runtime.operations.shell(GoogleSync.grantCommand, limit: .seconds(60))
            if result?.exitCode == 0 {
                print("iDroid: Google sync permissions given")
                return
            }
        }
    }

    /// Some time after each leave, the apps that are not for chat go to rest. A short look at another
    /// app costs nothing, and the whole list is gone through once in a while only.
    private func limitApps() async {
        let defaults = UserDefaults.standard
        let limited = "idroid.appsAreLimited"
        var done = false
        var behind = 0
        var lastFull: ContinuousClock.Instant?
        let began = ContinuousClock.now
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(3))
            guard let runtime, runtime.pause.guestCanBeAsked else { continue }
            behind = runtime.pause.phase == .media ? behind + 1 : 0
            let wanted = IDroidOnline.isWanted
                && (defaults.object(forKey: IDroidLimitAppsRow.key) as? Bool ?? true)
            if !wanted {
                done = false
                if defaults.bool(forKey: limited),
                   let result = try? await runtime.operations.shell(BackgroundApps.liftCommand, limit: .seconds(120)),
                   result.exitCode == 0 {
                    defaults.set(false, forKey: limited)
                }
            } else if runtime.pause.phase != .media {
                if done {
                    _ = try? await runtime.operations.shell(BackgroundApps.wakeCommand, limit: .seconds(20))
                }
                done = false
                if lastFull == nil, ContinuousClock.now - began > .seconds(120) {
                    lastFull = .now
                    defaults.set(true, forKey: limited)
                    _ = try? await runtime.operations.shell(BackgroundApps.limitInFrontCommand, limit: .seconds(180))
                }
            } else if !done, behind >= 5 {
                done = true
                defaults.set(true, forKey: limited)
                var result: ShellResult?
                if lastFull.map({ ContinuousClock.now - $0 > .seconds(900) }) ?? true {
                    lastFull = .now
                    result = try? await runtime.operations.shell(BackgroundApps.limitCommand, limit: .seconds(180))
                }
                if runtime.pause.phase == .media {
                    _ = try? await runtime.operations.shell(BackgroundApps.sleepCommand, limit: .seconds(30))
                }
                print("iDroid: background apps \(result?.exitCode == 0 ? "limited" : "as they were")")
            }
        }
    }

    /// A number called in Android is called by the iPhone, which has the SIM.
    /// iOS asks the person first. One wait in Android's log, and no polling.
    private func servePhone() async {
        for _ in 0..<3 {
            if await installHelper() { break }
            try? await Task.sleep(for: .seconds(20))
        }
        var since: String?
        while !Task.isCancelled {
            guard let runtime, runtime.pause.phase == .foreground, runtime.pause.guestCanBeAsked else {
                since = nil
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            if since == nil {
                let now = try? await runtime.operations.shell("date +%s.%N | cut -c1-14", limit: .seconds(20))
                since = now?.text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let time = since, let command = AndroidHelper.phoneCommand(since: time, wait: 1_500) {
                let began = ContinuousClock.now
                let result = try? await runtime.operations.shell(command, limit: .seconds(1_600))
                if let request = AndroidHelper.phoneRequest(in: result?.text ?? "") {
                    // Not the same line again.
                    since = nil
                    // Asked for long ago, or while the person was away: not now.
                    if !Task.isCancelled, UIApplication.shared.applicationState == .active {
                        _ = await UIApplication.shared.open(request.url)
                    }
                } else if ContinuousClock.now - began < .seconds(2) {
                    since = nil
                }
            } else {
                since = nil
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// Whether the app in Android took the words.
    private func reply(_ key: String, _ text: String) async -> Bool {
        let command = AndroidHelper.replyCommand(key: key, text: text)
        replied[key] = text
        for attempt in 0..<3 {
            guard let runtime, runtime.pause.guestCanBeAsked else { break }
            // With no answer the words may have arrived: sending them again could send them twice.
            guard let result = try? await runtime.operations.shell(command, limit: .seconds(20)) else { break }
            switch AndroidHelper.parseReply(result.text) {
            case .sent: return true
            case .refused:
                replied[key] = nil
                return false
            case .notReady:
                if attempt == 0 { _ = await installHelper() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        replied[key] = nil
        return false
    }

    private func watch() async {
        var since: String?
        var wait = NotificationWait()
        while !Task.isCancelled {
            guard IDroidOnline.isOn, let runtime, runtime.pause.phase == .media, runtime.pause.guestCanBeAsked else {
                since = nil
                known = nil
                wait = NotificationWait()
                try? await Task.sleep(for: .seconds(1))
                continue
            }
            let seconds = wait.seconds
            let waited = since != nil
            let command = AndroidNotificationList.command(since: since, wait: seconds)
                + "; " + AndroidHelper.listCommand
            let began = ContinuousClock.now
            let result = try? await runtime.operations.shell(command, limit: .seconds(seconds + 40))
            let timedOut = waited && ContinuousClock.now - began >= .seconds(seconds)
            if let answer = result.flatMap({ AndroidNotificationList.parse($0.text) }) {
                since = answer.time
                // The person came back meanwhile: Android shows its own.
                if runtime.pause.phase == .media {
                    let foundNew = await tell(
                        answer.notifications, replyable: AndroidHelper.replyable(in: result?.text ?? ""))
                    if waited {
                        let rings = answer.notifications.contains(where: \.isIncomingCall)
                        wait.answered(timedOut: timedOut, foundNew: foundNew, rings: rings)
                    }
                }
            }
            // An app that posts all the time does not keep Android busy.
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// Returns whether one of them was new.
    private func tell(_ notifications: [AndroidNotification], replyable: Set<String>) async -> Bool {
        var now: [String: String] = [:]
        var fresh: [AndroidNotification] = []
        for notification in notifications where notification.isWorthTelling {
            let words = "\(notification.isIncomingCall)\n\(notification.title ?? "")\n\(notification.text ?? "")"
            now[notification.key] = words
            // A call that rings as the person leaves is still to be answered.
            let isNew = known.map { $0[notification.key] != words } ?? notification.isIncomingCall
            if isNew, let words = replied[notification.key], notification.text?.hasSuffix(words) == true { continue }
            if isNew { fresh.append(notification) }
        }
        let gone = (known ?? [:]).keys.filter { now[$0] == nil }
        known = now
        let center = UNUserNotificationCenter.current()
        // Read or answered elsewhere, or a call that stopped ringing.
        if !gone.isEmpty { center.removeDeliveredNotifications(withIdentifiers: Array(gone)) }
        for notification in fresh {
            let app = await self.app(notification.package)
            let label = app.label ?? notification.package
            let content = UNMutableNotificationContent()
            content.threadIdentifier = notification.package
            if let icon = app.iconData.flatMap(Self.attachment) { content.attachments = [icon] }
            if notification.isIncomingCall {
                content.title = notification.title ?? label
                content.subtitle = "Incoming call \u{00B7} \(label)"
                content.body = "Open iDroid to answer."
                content.sound = .defaultRingtone
            } else {
                content.title = notification.title ?? label
                content.subtitle = label
                content.body = notification.text ?? ""
                content.sound = .default
                if replyable.contains(notification.key) { content.categoryIdentifier = IDroidOnline.replyCategory }
            }
            try? await center.add(UNNotificationRequest(identifier: notification.key, content: content, trigger: nil))
        }
        return !fresh.isEmpty
    }

    /// What the host's own cache knows of the app: its name and its icon.
    private func app(_ package: String) async -> MediaAppInfo {
        let resolve = StoredMediaApps(store: { [weak runtime] in runtime?.model?.androidApps.store }).resolver()
        return await Task.detached { resolve(package) }.value
    }

    /// The icon beside the words. iOS takes the file for itself.
    private static func attachment(_ png: Data) -> UNNotificationAttachment? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        guard (try? png.write(to: file)) != nil else { return nil }
        guard let attachment = try? UNNotificationAttachment(identifier: "icon", url: file) else {
            try? FileManager.default.removeItem(at: file)
            return nil
        }
        return attachment
    }
}
