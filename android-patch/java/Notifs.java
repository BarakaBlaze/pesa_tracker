package com.pesa.pesa_app;

import android.app.AlarmManager;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import org.json.JSONArray;
import org.json.JSONObject;

/** Schedules the reminder notifications with Android's alarm service and remembers them for after a reboot. */
final class Notifs {
    static final String CHANNEL = "pesa_reminders";
    private static final String PREFS = "pesa_notifs";
    private static final String KEY = "list";

    private Notifs() {}

    static void ensureChannel(Context c) {
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
            nm.createNotificationChannel(new NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_DEFAULT));
        }
    }

    private static PendingIntent pending(Context c, int id, String title, String body, int flags) {
        Intent i = new Intent(c, NotifReceiver.class);
        i.setAction("com.pesa.REMIND." + id);
        i.putExtra("id", id);
        i.putExtra("title", title);
        i.putExtra("body", body);
        return PendingIntent.getBroadcast(c, id, i, flags | PendingIntent.FLAG_IMMUTABLE);
    }

    static void cancelAll(Context c) {
        SharedPreferences sp = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        try {
            JSONArray old = new JSONArray(sp.getString(KEY, "[]"));
            for (int k = 0; k < old.length(); k++) {
                int id = old.getJSONObject(k).getInt("id");
                PendingIntent pi = pending(c, id, "", "", PendingIntent.FLAG_NO_CREATE);
                if (pi != null) {
                    am.cancel(pi);
                    pi.cancel();
                }
            }
        } catch (Exception ignored) {
        }
        sp.edit().remove(KEY).apply();
    }

    static void schedule(Context c, JSONArray list) {
        cancelAll(c);
        c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, list.toString()).apply();
        arm(c, list);
    }

    static void rearm(Context c) {
        try {
            arm(c, new JSONArray(c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, "[]")));
        } catch (Exception ignored) {
        }
    }

    private static void arm(Context c, JSONArray list) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        long now = System.currentTimeMillis();
        for (int k = 0; k < list.length(); k++) {
            try {
                JSONObject o = list.getJSONObject(k);
                long at = o.getLong("at");
                if (at <= now) continue;
                PendingIntent pi = pending(c, o.getInt("id"), o.getString("title"), o.getString("body"), PendingIntent.FLAG_UPDATE_CURRENT);
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi);
            } catch (Exception ignored) {
            }
        }
    }
}
