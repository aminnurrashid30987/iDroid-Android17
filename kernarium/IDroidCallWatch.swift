// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import CallKit
import UIKit
import UserNotifications

/// This iPhone's own calls, as far as iOS tells an app: that one rings, is
/// talked on or has ended, and never whose it is. Android shows it in its
/// status bar; the call itself is answered in iOS's banner. Who went to a
/// call and left iDroid is offered the way back when it ends.
@MainActor
final class IDroidCallWatch: NSObject, CXCallObserverDelegate {
    static let shared = IDroidCallWatch()
    private static let notice = "idroid.call-ended"

    private weak var runtime: LiveRuntime?
    private var observer: CXCallObserver?
    private var task: Task<Void, Never>?
    private var state = HostCall.none
    private var shown = HostCall.none

    /// Android has booted.
    func start(_ runtime: LiveRuntime) {
        stop()
        self.runtime = runtime
        let observer = CXCallObserver()
        observer.setDelegate(self, queue: .main)
        self.observer = observer
        state = Self.state(of: observer.calls)
        task = Task { [weak self] in await self?.run() }
    }

    func stop() {
        task?.cancel()
        task = nil
        observer?.setDelegate(nil, queue: nil)
        observer = nil
        runtime = nil
        state = .none
        shown = .none
    }

    nonisolated func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        MainActor.assumeIsolated { changed() }
    }

    private func changed() {
        guard let observer else { return }
        let before = state
        state = Self.state(of: observer.calls)
        let center = UNUserNotificationCenter.current()
        if state != .none {
            center.removeDeliveredNotifications(withIdentifiers: [Self.notice])
        } else if before == .talking, UIApplication.shared.applicationState == .background {
            let content = UNMutableNotificationContent()
            content.title = "Call ended"
            content.body = "Tap to go back to Android."
            center.add(UNNotificationRequest(identifier: Self.notice, content: content, trigger: nil))
        }
    }

    private static func state(of calls: [CXCall]) -> HostCall {
        let standing = calls.filter { !$0.hasEnded }
        if standing.contains(where: { $0.hasConnected || $0.isOutgoing }) { return .talking }
        return standing.isEmpty ? .none : .ringing
    }

    /// Android is told of the last state, however quickly they followed.
    private func run() async {
        while !Task.isCancelled {
            if state != shown, let runtime, runtime.pause.guestCanBeAsked {
                let now = state
                let result = try? await runtime.operations.shell(AndroidHelper.callCommand(now), limit: .seconds(15))
                if AndroidHelper.tookCall(result?.text ?? "") {
                    shown = now
                } else {
                    try? await Task.sleep(for: .seconds(10))
                }
            }
            try? await Task.sleep(for: .milliseconds(700))
        }
    }
}
