// SPDX-License-Identifier: GPL-2.0-or-later
package com.idroid.helper;

import android.os.IBinder;

import java.lang.reflect.Method;

/**
 * The iPhone's mobile network in Android's status bar. Run by the adb shell with {@code app_process},
 * since only the shell and the system may add an icon there: {@code Bar 5G}, or {@code Bar none}.
 */
public final class Bar {
    private static final String SLOT = "idroid_mobile";

    public static void main(String[] words) throws Exception {
        int icon = switch (words.length == 1 ? words[0] : "") {
            case "2G" -> R.drawable.net_2g;
            case "3G" -> R.drawable.net_3g;
            case "4G" -> R.drawable.net_4g;
            case "5G" -> R.drawable.net_5g;
            case "data" -> R.drawable.net_data;
            case "none" -> 0;
            default -> throw new IllegalArgumentException("2G, 3G, 4G, 5G, data or none");
        };
        IBinder binder = (IBinder) Class.forName("android.os.ServiceManager")
                .getMethod("getService", String.class).invoke(null, "statusbar");
        Object bar = Class.forName("com.android.internal.statusbar.IStatusBarService$Stub")
                .getMethod("asInterface", IBinder.class).invoke(null, binder);
        Class<?> type = Class.forName("com.android.internal.statusbar.IStatusBarService");
        if (icon == 0) {
            type.getMethod("removeIcon", String.class).invoke(bar, SLOT);
        } else {
            Method set = type.getMethod("setIcon", String.class, String.class, int.class, int.class, String.class);
            set.invoke(bar, SLOT, "com.idroid.helper", icon, 0, "Mobile data: " + words[0]);
        }
        System.out.println("idroid:bar");
    }
}