#!/usr/bin/env python3
"""Adds the Pesa native code to the Android project that `flutter create` generated.
Run from the repository root after creating the android/ folder."""
import os, re, shutil, sys

root = os.getcwd()
pkg_dir = os.path.join(root, 'android', 'app', 'src', 'main', 'java', 'com', 'pesa', 'pesa_app')
patch = os.path.join(root, 'android-patch')

# 1. native code (Java) replaces the generated Kotlin MainActivity
shutil.rmtree(os.path.join(root, 'android', 'app', 'src', 'main', 'kotlin'), ignore_errors=True)
os.makedirs(pkg_dir, exist_ok=True)
for f in os.listdir(os.path.join(patch, 'java')):
    shutil.copy(os.path.join(patch, 'java', f), pkg_dir)
# resources: file-sharing paths, app icon (normal + adaptive) and its background colour
shutil.copytree(os.path.join(patch, 'res'), os.path.join(root, 'android', 'app', 'src', 'main', 'res'), dirs_exist_ok=True)

# 2. manifest: permissions, reminder receivers, file sharing provider, app name
mp = os.path.join(root, 'android', 'app', 'src', 'main', 'AndroidManifest.xml')
m = open(mp, encoding='utf-8').read()
perms = ('\n    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>'
         '\n    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>'
         '\n    <uses-permission android:name="android.permission.INTERNET"/>'
         '\n    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>')
components = '''
        <receiver android:name=".NotifReceiver" android:exported="false"/>
        <receiver android:name=".BootReceiver" android:exported="true">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
            </intent-filter>
        </receiver>
        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/file_paths"/>
        </provider>
    '''
if 'NotifReceiver' not in m:
    m, n1 = re.subn(r'(<manifest[^>]*>)', lambda x: x.group(1) + perms, m, count=1)
    m, n2 = re.subn(r'</application>', lambda x: components + '</application>', m, count=1)
    if n1 != 1 or n2 != 1:
        sys.exit('could not patch AndroidManifest.xml')
m = re.sub(r'android:label="[^"]*"', 'android:label="Pesa"', m, count=1)
open(mp, 'w', encoding='utf-8').write(m)

# 3. gradle (works for build.gradle and build.gradle.kts)
for name in ('build.gradle.kts', 'build.gradle'):
    gp = os.path.join(root, 'android', 'app', name)
    if os.path.exists(gp):
        g = open(gp, encoding='utf-8').read()
        g = re.sub(r'minSdk(Version)?[ =]+flutter\.minSdkVersion', 'minSdk = 24', g)
        if 'pesa-native' not in g:
            kts = name.endswith('.kts')
            if kts:
                deps = ('implementation("androidx.core:core:1.13.1")\n    implementation("androidx.work:work-runtime:2.9.1")\n'
                        '    implementation("com.google.android.gms:play-services-auth:21.2.0")')
                sign = ('    signingConfigs {\n        create("pesa") {\n            storeFile = file("pesa-debug.keystore")\n'
                        '            storePassword = "android"\n            keyAlias = "androiddebugkey"\n            keyPassword = "android"\n        }\n    }\n'
                        '    buildTypes {\n        getByName("release") {\n            signingConfig = signingConfigs.getByName("pesa")\n            isMinifyEnabled = false\n            isShrinkResources = false\n        }\n    }\n')
            else:
                deps = ("implementation 'androidx.core:core:1.13.1'\n    implementation 'androidx.work:work-runtime:2.9.1'\n"
                        "    implementation 'com.google.android.gms:play-services-auth:21.2.0'")
                sign = ("    signingConfigs {\n        pesa {\n            storeFile file('pesa-debug.keystore')\n"
                        "            storePassword 'android'\n            keyAlias 'androiddebugkey'\n            keyPassword 'android'\n        }\n    }\n"
                        "    buildTypes {\n        release {\n            signingConfig signingConfigs.pesa\n            minifyEnabled false\n            shrinkResources false\n        }\n    }\n")
            g += ('\n// pesa-native\nandroid {\n    lint {\n        abortOnError = false\n        checkReleaseBuilds = false\n    }\n%s}\n'
                  'dependencies {\n    %s\n}\n') % (sign, deps)
            # the same signing key every time, so the Google sign-in fingerprint never changes
            ks = os.path.join(root, 'pesa-debug.keystore')
            if os.path.exists(ks):
                shutil.copy(ks, os.path.join(root, 'android', 'app', 'pesa-debug.keystore'))
            else:
                sys.exit('pesa-debug.keystore is missing from the repository root')
        open(gp, 'w', encoding='utf-8').write(g)
        break
else:
    sys.exit('no app/build.gradle found')
print('Pesa native code added.')
