// SPDX-License-Identifier: GPL-2.0-or-later
package com.idroid.helper;

import android.app.Notification;
import android.app.PendingIntent;
import android.app.RemoteInput;
import android.content.Intent;
import android.os.Bundle;
import android.service.notification.NotificationListenerService;
import android.service.notification.StatusBarNotification;

/** Holds Android's notification access, so that a reply typed on iOS reaches the app it is for. */
public final class Listener extends NotificationListenerService {
    static volatile Listener connected;

    @Override
    public void onListenerConnected() {
        connected = this;
    }

    @Override
    public void onListenerDisconnected() {
        connected = null;
    }

    @Override
    public void onDestroy() {
        connected = null;
        super.onDestroy();
    }

    /** The action that takes typed words: the first one, as Android's own shade shows it. */
    static Notification.Action replyOf(StatusBarNotification shown) {
        Notification.Action[] actions = shown.getNotification().actions;
        if (actions == null) {
            return null;
        }
        for (Notification.Action action : actions) {
            if (action.actionIntent != null && !action.isAuthenticationRequired() && inputOf(action) != null) {
                return action;
            }
        }
        return null;
    }

    private static RemoteInput inputOf(Notification.Action action) {
        RemoteInput[] inputs = action.getRemoteInputs();
        if (inputs != null) {
            for (RemoteInput input : inputs) {
                if (input.getAllowFreeFormInput()) {
                    return input;
                }
            }
        }
        return null;
    }

    /** Null when the app was handed the words, or why it was not. */
    String reply(String key, String text) {
        StatusBarNotification[] shown = getActiveNotifications(new String[] {key});
        if (shown == null || shown.length == 0) {
            return "gone";
        }
        Notification.Action action = replyOf(shown[0]);
        if (action == null) {
            return "noreply";
        }
        RemoteInput input = inputOf(action);
        Bundle results = new Bundle();
        results.putCharSequence(input.getResultKey(), text);
        Intent answer = new Intent();
        RemoteInput.addResultsToIntent(action.getRemoteInputs(), answer, results);
        RemoteInput.setResultsSource(answer, RemoteInput.SOURCE_FREE_FORM_INPUT);
        try {
            action.actionIntent.send(this, 0, answer);
            return null;
        } catch (PendingIntent.CanceledException ended) {
            return "gone";
        }
    }
}
