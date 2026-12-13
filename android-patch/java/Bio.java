package com.pesa.pesa_app;

import android.annotation.TargetApi;
import android.app.Activity;
import android.hardware.biometrics.BiometricManager;
import android.hardware.biometrics.BiometricPrompt;
import android.os.CancellationSignal;
import java.util.concurrent.atomic.AtomicBoolean;

/** Fingerprint / face unlock using the phone's own prompt (Android 10 and newer). */
@TargetApi(29)
final class Bio {
    interface Done {
        void finished(boolean ok);
    }

    private Bio() {}

    @SuppressWarnings("deprecation")
    static boolean available(Activity a) {
        BiometricManager bm = a.getSystemService(BiometricManager.class);
        return bm != null && bm.canAuthenticate() == BiometricManager.BIOMETRIC_SUCCESS;
    }

    static void ask(Activity a, String title, Done done) {
        final AtomicBoolean replied = new AtomicBoolean(false);
        final Done once = ok -> {
            if (replied.compareAndSet(false, true)) done.finished(ok);
        };
        BiometricPrompt prompt = new BiometricPrompt.Builder(a)
                .setTitle(title)
                .setNegativeButton("Use PIN", a.getMainExecutor(), (d, w) -> once.finished(false))
                .build();
        prompt.authenticate(new CancellationSignal(), a.getMainExecutor(), new BiometricPrompt.AuthenticationCallback() {
            @Override
            public void onAuthenticationSucceeded(BiometricPrompt.AuthenticationResult r) {
                once.finished(true);
            }

            @Override
            public void onAuthenticationError(int code, CharSequence msg) {
                once.finished(false);
            }
        });
    }
}
