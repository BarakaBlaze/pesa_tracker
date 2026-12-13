#!/usr/bin/env bash
# Installs the release APK on the emulator, opens it, and prints what happened.
adb install -r build/app/outputs/flutter-apk/app-release.apk || { echo "INSTALL FAILED"; exit 0; }
adb logcat -c
adb shell monkey -p com.pesa.pesa_app -c android.intent.category.LAUNCHER 1
sleep 25
echo "===== IS THE APP RUNNING? ====="
adb shell pidof com.pesa.pesa_app && echo "YES, running" || echo "NO, it crashed or never started"
echo "===== CRASH LOG ====="
adb logcat -d -b crash | head -80
adb logcat -d | grep -E "FATAL EXCEPTION|AndroidRuntime|ClassNotFound|NoSuchMethod|UnsatisfiedLink|com.pesa.pesa_app.*(Exception|Error)" -A12 | head -120
echo "===== END ====="
adb exec-out screencap -p > screen.png || true
exit 0
