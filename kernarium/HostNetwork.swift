// SPDX-License-Identifier: GPL-2.0-or-later

import Foundation

/// The network this device is on, as Android's status bar is to show it.
/// Android itself only ever sees one virtual Wi-Fi network.
public enum HostNetwork: Equatable, Sendable {
    case wifi
    /// With iOS's name for the radio, or nil where it gives none.
    case cellular(String?)
    case none

    /// What `Bar` in the helper app (`helper/`) takes.
    var icon: String {
        guard case .cellular(let radio) = self else { return "none" }
        guard let radio else { return "data" }
        if radio.contains("NR") { return "5G" }
        if radio.hasSuffix("LTE") { return "4G" }
        if radio.hasSuffix("Edge") || radio.hasSuffix("GPRS") || radio.hasSuffix("CDMA1x") { return "2G" }
        return "3G"
    }

    /// The same picture in Android for both.
    public func looksLike(_ other: HostNetwork) -> Bool {
        icon == other.icon && (self == .wifi) == (other == .wifi)
    }

    /// Shows this network in Android. On mobile data Android also takes its
    /// own network as metered, so that large downloads wait for Wi-Fi. Only
    /// what iDroid changed is ever put back.
    public var command: String {
        var parts = [
            "p=$(pm path com.idroid.helper | cut -d: -f2)",
            "l=$(settings get secure icon_blacklist)",
            "[ \"$l\" = null ] && l=rotate,headset",
        ]
        if self == .wifi {
            parts.append(
                "if [ \"$(settings get global idroid_wifi_hidden)\" = 1 ]; then "
                    + "l=$(echo \",$l,\" | sed 's/,wifi,/,/; s/^,//; s/,$//'); "
                    + "if [ \"$l\" = rotate,headset ] || [ -z \"$l\" ]; then settings delete secure icon_blacklist; "
                    + "else settings put secure icon_blacklist \"$l\"; fi; "
                    + "settings delete global idroid_wifi_hidden; fi")
        } else {
            parts.append(
                "case \",$l,\" in *,wifi,*) ;; *) settings put global idroid_wifi_hidden 1; "
                    + "settings put secure icon_blacklist \"$l,wifi\";; esac")
        }
        if case .cellular = self {
            parts.append(
                "if cmd netpolicy list wifi-networks | grep -q '^VirtWifi;none'; then "
                    + "settings put global idroid_metered 1; cmd netpolicy set metered-network VirtWifi true; fi")
        } else {
            parts.append(
                "if [ \"$(settings get global idroid_metered)\" = 1 ]; then "
                    + "cmd netpolicy set metered-network VirtWifi undefined; settings delete global idroid_metered; fi")
        }
        parts.append("CLASSPATH=$p app_process / com.idroid.helper.Bar \(icon) | grep -q idroid:bar")
        return parts.joined(separator: "; ")
    }
}
