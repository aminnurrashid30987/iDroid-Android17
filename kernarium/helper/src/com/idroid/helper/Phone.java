// SPDX-License-Identifier: GPL-2.0-or-later
package com.idroid.helper;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.database.Cursor;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.provider.ContactsContract.CommonDataKinds;
import android.text.InputType;
import android.util.Base64;
import android.util.Log;
import android.view.Gravity;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.Toast;

import java.nio.charset.StandardCharsets;

/**
 * Calls and text messages go to the iPhone, which has the SIM. A number another app wants to call
 * is handed over at once; opened from the launcher, this asks for one. iDroid reads the request
 * from the log, and iOS asks the person before it calls.
 */
public final class Phone extends Activity {
    static final String TAG = "IDROIDHOST";

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        Uri asked = getIntent().getData();
        if (asked != null && asked.getSchemeSpecificPart() != null) {
            String scheme = asked.getScheme();
            String number = asked.getSchemeSpecificPart().split("\\?", 2)[0];
            if ("tel".equals(scheme)) {
                if (!number.isEmpty()) {
                    hand("tel", number, "");
                    finish();
                    return;
                }
            } else {
                String body = getIntent().getStringExtra("sms_body");
                if (body == null) {
                    body = getIntent().getStringExtra(Intent.EXTRA_TEXT);
                }
                hand("sms", number, body == null ? "" : body);
                finish();
                return;
            }
        }
        ask();
    }

    private EditText number;

    /** The app's own page: a number, its keys, and whom to call. */
    private void ask() {
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setGravity(Gravity.CENTER);
        page.setPadding(dp(24), dp(8), dp(24), dp(16));
        page.setFitsSystemWindows(true);
        number = new EditText(this);
        number.setInputType(InputType.TYPE_CLASS_PHONE);
        number.setShowSoftInputOnFocus(false);
        number.setBackground(null);
        number.setTextSize(34);
        number.setGravity(Gravity.CENTER);
        page.addView(number, new LinearLayout.LayoutParams(-1, 0, 1));
        for (String keys : new String[] {"123", "456", "789", "+0<"}) {
            LinearLayout row = row();
            for (char key : keys.toCharArray()) {
                boolean erases = key == '<';
                TextView view = round(erases ? "\u232B" : String.valueOf(key), 28, 0);
                view.setContentDescription(erases ? "Delete" : String.valueOf(key));
                view.setOnClickListener(pressed -> {
                    if (erases) {
                        int end = number.length();
                        if (end > 0) {
                            number.getText().delete(end - 1, end);
                        }
                    } else {
                        number.append(String.valueOf(key));
                    }
                });
                if (erases) {
                    view.setOnLongClickListener(pressed -> {
                        number.setText("");
                        return true;
                    });
                }
                row.addView(view, cell());
            }
            page.addView(row);
        }
        LinearLayout row = row();
        TextView contacts = round("Contacts", 15, 0);
        contacts.setOnClickListener(pressed -> pick());
        TextView call = round("Call", 20, 0xFF2E9E4F);
        call.setOnClickListener(pressed -> hand("tel", number.getText().toString(), ""));
        TextView message = round("Message", 15, 0);
        message.setOnClickListener(pressed -> hand("sms", number.getText().toString(), ""));
        row.addView(contacts, cell());
        row.addView(call, cell());
        row.addView(message, cell());
        page.addView(row);
        TextView note = new TextView(this);
        note.setText("Calls are made by this iPhone with its own SIM.");
        note.setGravity(Gravity.CENTER);
        note.setPadding(0, dp(12), 0, 0);
        page.addView(note);
        setContentView(page);
    }

    /** One number from Android's contacts: the person's choice is the permission to read it. */
    private void pick() {
        try {
            startActivityForResult(new Intent(Intent.ACTION_PICK, CommonDataKinds.Phone.CONTENT_URI), 1);
        } catch (ActivityNotFoundException none) {
            Toast.makeText(this, "Android has no contacts app", Toast.LENGTH_SHORT).show();
        }
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (result != RESULT_OK || data == null || data.getData() == null || number == null) {
            return;
        }
        try (Cursor chosen = getContentResolver().query(
                data.getData(), new String[] {CommonDataKinds.Phone.NUMBER}, null, null, null)) {
            if (chosen != null && chosen.moveToFirst()) {
                number.setText(chosen.getString(0));
                number.setSelection(number.length());
            }
        } catch (RuntimeException unreadable) {
            Toast.makeText(this, "That number could not be read", Toast.LENGTH_SHORT).show();
        }
    }

    private LinearLayout row() {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER);
        return row;
    }

    private LinearLayout.LayoutParams cell() {
        LinearLayout.LayoutParams cell = new LinearLayout.LayoutParams(0, dp(68), 1);
        cell.setMargins(dp(6), dp(6), dp(6), dp(6));
        return cell;
    }

    /** {@code color} 0 is the plain key of the theme. */
    private TextView round(String text, int size, int color) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setTextSize(size);
        view.setGravity(Gravity.CENTER);
        view.setClickable(true);
        if (color != 0) {
            view.setTextColor(0xFFFFFFFF);
        }
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius(dp(34));
        shape.setColor(color != 0 ? color : 0x22808080);
        view.setBackground(new RippleDrawable(ColorStateList.valueOf(0x44808080), shape, null));
        return view;
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
    private static void hand(String scheme, String number, String body) {
        String words = scheme + "\n" + number + "\n" + (body.length() > 1000 ? body.substring(0, 1000) : body);
        Log.i(TAG, Base64.encodeToString(words.getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP));
    }
}
