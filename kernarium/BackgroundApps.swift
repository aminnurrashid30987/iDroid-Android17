// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// Which of the person's Android apps may work while iDroid is behind another
/// app: the chat apps, and what Android itself needs. The rest are put in
/// Android's own "restricted" standby bucket and their idle processes end, as
/// iOS does with its apps. Android lifts that when the person opens the app.
public enum BackgroundApps {
    public static let kept = [
        "com.whatsapp", "com.whatsapp.w4b", "org.telegram.messenger", "org.telegram.messenger.web",
    ]
    private static let own = ["com.idroid.helper", "com.topjohnwu.magisk"]

    /// `am kill` ends only what Android may end at any time: never an app that
    /// plays, navigates or is on the screen.
    public static let limitCommand = """
        keep=" \(kept.joined(separator: " ")) "; own=" \(own.joined(separator: " ")) "
        s=" $(cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -n 1) \
        $(settings get secure default_input_method) \
        $(settings get secure enabled_accessibility_services | tr : ' ') \
        $(settings get secure enabled_notification_listeners | tr : ' ') \
        $(settings get secure always_on_vpn_app)/ "
        for p in $(pm list packages -3 | cut -d: -f2); do
        case "$own" in *" $p "*) continue;; esac
        case "$keep" in *" $p "*) cmd deviceidle whitelist +$p; am set-standby-bucket $p active; continue;; esac
        case "$s" in *" $p/"*) continue;; esac
        am set-standby-bucket $p restricted; am kill $p
        done >/dev/null 2>&1
        """

    /// The same shortly after Android's start, while the person uses it: nothing they left open ends.
    public static let limitInFrontCommand = limitCommand.replacingOccurrences(of: "; am kill $p", with: "")

    /// Each change of app draws half the frames, without blur. Only values nobody has chosen.
    public static let lightMotionCommand = """
        for s in window_animation_scale transition_animation_scale animator_duration_scale; do
        case "$(settings get global $s)" in null|1|1.0) settings put global $s 0.5;; esac
        done
        case "$(settings get global disable_window_blurs)" in null|0) settings put global disable_window_blurs 1;; esac
        """

    /// Android's light sleep while it is behind: what is not a chat app or
    /// Google's push service waits for its turn with the network, jobs and
    /// syncs. The deep sleep stays off, as it would hold back alarms too.
    public static let allowSleepCommand = "cmd deviceidle disable deep; cmd deviceidle enable light"
    public static let sleepCommand = """
        pm path com.google.android.gms >/dev/null && cmd deviceidle whitelist +com.google.android.gms >/dev/null
        cmd deviceidle force-idle light
        """
    public static let wakeCommand = "cmd deviceidle unforce"

    /// Gives every app back to Android's own judgement.
    public static let liftCommand = """
        for p in $(pm list packages -3 | cut -d: -f2); do am set-standby-bucket $p working_set; done >/dev/null 2>&1
        """
}
