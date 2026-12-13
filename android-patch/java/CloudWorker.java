package com.pesa.pesa_app;

import android.content.Context;
import androidx.annotation.NonNull;
import androidx.work.Constraints;
import androidx.work.ExistingPeriodicWorkPolicy;
import androidx.work.NetworkType;
import androidx.work.PeriodicWorkRequest;
import androidx.work.WorkManager;
import androidx.work.Worker;
import androidx.work.WorkerParameters;
import java.util.concurrent.TimeUnit;

/** Runs in the background (even when the app is closed) and copies the latest data to Google Drive. */
public class CloudWorker extends Worker {
    static final String NAME = "pesa-auto-backup";

    public CloudWorker(@NonNull Context c, @NonNull WorkerParameters p) {
        super(c, p);
    }

    @NonNull
    @Override
    public Result doWork() {
        Context c = getApplicationContext();
        try {
            if (Cloud.account(c) == null) return Result.success(); // signed out: nothing to do
            Cloud.backupFromFile(c);
            return Result.success();
        } catch (java.io.IOException e) {
            Cloud.prefs(c).edit().putString("last_err", "No internet. Will try again.").apply();
            return Result.retry();
        } catch (Exception e) {
            Cloud.prefs(c).edit().putString("last_err", String.valueOf(e.getMessage())).apply();
            return Result.failure();
        }
    }

    /** freq: off, daily, weekly or monthly. */
    public static void set(Context c, String freq) {
        c = c.getApplicationContext();
        Cloud.prefs(c).edit().putString("freq", freq).apply();
        WorkManager wm = WorkManager.getInstance(c);
        long days = "daily".equals(freq) ? 1 : "weekly".equals(freq) ? 7 : "monthly".equals(freq) ? 30 : 0;
        if (days == 0) {
            wm.cancelUniqueWork(NAME);
            return;
        }
        Constraints cons = new Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build();
        PeriodicWorkRequest req = new PeriodicWorkRequest.Builder(CloudWorker.class, days, TimeUnit.DAYS).setConstraints(cons).build();
        wm.enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.UPDATE, req);
    }
}
