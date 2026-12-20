// SPDX-License-Identifier: GPL-2.0-or-later
package com.idroid.helper;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.service.notification.StatusBarNotification;
import android.util.Base64;

import java.nio.charset.StandardCharsets;

/**
 * What iDroid asks with {@code am broadcast}, which prints the answer. Words go both ways in
 * base64, so that nothing in them can be a command.
 */
public final class Commands extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        Listener listener = Listener.connected;
        String action = intent.getAction();
        if (listener == null || action == null) {
            setResultData("idroid:notready");
            return;
        }
        try {
            if (action.equals("com.idroid.helper.REPLY")) {
                String problem = listener.reply(words(intent, "key"), words(intent, "text"));
                setResultData("idroid:" + (problem == null ? "sent" : problem));
            } else if (action.equals("com.idroid.helper.LIST")) {
                StringBuilder keys = new StringBuilder("idroid:keys");
                for (StatusBarNotification shown : listener.getActiveNotifications()) {
                    if (Listener.replyOf(shown) != null) {
                        keys.append(',').append(Base64.encodeToString(
                                shown.getKey().getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP));
                    }
                }
                setResultData(keys.toString());
            }
        } catch (RuntimeException problem) {
            setResultData("idroid:failed");
        }
    }

    private static String words(Intent intent, String name) {
        String coded = intent.getStringExtra(name);
        return new String(Base64.decode(coded == null ? "" : coded, Base64.DEFAULT), StandardCharsets.UTF_8);
    }
}
