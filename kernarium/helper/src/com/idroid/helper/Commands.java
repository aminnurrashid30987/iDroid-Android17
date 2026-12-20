// SPDX-License-Identifier: GPL-2.0-or-later
package com.idroid.helper;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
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
        if ("com.idroid.helper.CALL".equals(action)) {
            show(context, intent.getStringExtra("state"));
            setResultData("idroid:call");
            return;
        }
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

    /** The iPhone's own call: quiet, since iOS shows its banner over the same place. */
    private static void show(Context context, String state) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        boolean rings = "ringing".equals(state);
        if (!rings && !"talking".equals(state)) {
            manager.cancel(1);
            return;
        }
        manager.createNotificationChannel(
                new NotificationChannel("call", "iPhone calls", NotificationManager.IMPORTANCE_LOW));
        manager.notify(1, new Notification.Builder(context, "call")
                .setSmallIcon(R.drawable.call)
                .setContentTitle(rings ? "Incoming call on iPhone" : "On a call")
                .setContentText(rings ? "Answer it in the banner at the top." : "The call is on this iPhone.")
                .setOngoing(true)
                .setShowWhen(!rings)
                .setUsesChronometer(!rings)
                .setWhen(System.currentTimeMillis())
                .setTimeoutAfter(rings ? 120_000 : 6 * 3_600_000)
                .build());
    }

    private static String words(Intent intent, String name) {
        String coded = intent.getStringExtra(name);
        return new String(Base64.decode(coded == null ? "" : coded, Base64.DEFAULT), StandardCharsets.UTF_8);
    }
}
