# Pesa: native Android app (Flutter), stages 1 to 4

A real Android app written in Flutter and Dart (not a web page inside an app).

## Build the APK online (no Android Studio)
1. Create a private repository on github.com and upload everything in this folder
   (the hidden `.github` folder may need creating by hand: Add file > Create new file >
   `.github/workflows/build-apk.yml`, then paste the contents of `github-workflow.yml`).
2. Actions tab > **Build Flutter APK** > Run workflow. The first build takes 10 to 15 minutes.
3. Download **pesa-flutter-apk** from the finished run, unzip it, and install `app-release.apk`.
   If the run turns red, open the failed step and send me its last lines.

The app installs as a separate app (`com.pesa.pesa_app`), so it can sit next to the old one.

## Move your data from the web/Capacitor app
Old app: Settings > Backup and currency > "Show backup as text instead" > copy the text.
New app: Settings > Restore from backup > Paste > Restore.
Everything is kept, including budgets, goals, debts, planned payments and shopping lists
(they are stored inside the file and will show up when those screens are added).

## What it contains
Home (Day/Week/Month/Year/All), accounts, records, add/edit/delete transactions with up to 3 photo attachments;
budgets, goals, debts (with Swahili/English reminder messages), planned payments, shopping lists;
real phone notifications at 9:00 (also after reboot); reports (overview, charts, cash flow, spending,
budget, goals, debts, net worth); PIN and fingerprint lock; Excel/CSV export and sharing; backup and restore;
light/dark theme.

## Status
Logic, reports, export and the Android Java were tested here. The screens were NOT built against real Flutter
(the SDK cannot be downloaded in my workspace), so the first GitHub build may show a few red lines.
Send me the last lines of the failed step and I will fix them.

## Google sign-in and Google Drive backup (stage 5)
Sign-in uses the official `google_sign_in` package (7.x: `initialize`, `authenticate`, silent sign-in at start, so you stay
signed in). Settings > Google Drive backup shows your Google name, e-mail and picture, with sign in, sign out, Back up now, Restore, and automatic backup (daily, weekly or monthly).
Automatic backup runs in the background (Android WorkManager), also when the app is closed, whenever there is internet.
On a fresh install with no records the app offers once to sign in and restore. The backup lives in the hidden app folder of
your own Drive. An empty app never overwrites a backup. Photos stay on the phone (they are not in the Drive file).

### One-time Google setup (about 10 minutes, free)
1. console.cloud.google.com > create a project "Pesa".
2. APIs and Services > Library > enable **Google Drive API**.
3. OAuth consent screen > External > fill the app name and your e-mail > Scopes: add `.../auth/drive.appdata`
   > Test users: add your own Gmail address (and anyone else who will sign in) while the app is in Testing.
4. Credentials > Create credentials > OAuth client ID > **Android**:
   package name `com.pesa.pesa_app`, SHA-1 `0D:95:52:FD:B4:4A:BD:13:3F:03:CB:49:C2:5C:8B:4A:C2:AC:7C:BC`
   (this is the key stored in `pesa-debug.keystore`; the build is always signed with it).
5. Create a second OAuth client ID of type **Web application** (no redirect URLs needed) and copy its Client ID.
   Paste it into `lib/google_config.dart` (`kGoogleServerClientId`). It is an identifier, not a secret.
   The app needs both clients: the Android one (package + SHA-1) and the Web one (as `serverClientId`).
6. Build the APK again and install.
Test users in Testing mode must re-authorise about every 7 days; publishing the consent screen removes that.

## Next stage
Sync with your PHP server (postponed).

## Backup and restore: how it works
**Where:** Settings > Google Drive backup. Sign-in does not ask for Drive; Google's permission screen (scope `drive.appdata` only,
never full Drive) appears the first time you tap Back up now, Restore backup, or switch on automatic backup.

**File:** one file `pesa-backup.json` in the hidden `appDataFolder`. Backing up again updates that file (extra copies are removed).
```
{ "app":"pesa", "v":1,
  "backup": { "format":"pesa-backup", "version":2, "created":"UTC time", "appVersion":"2.3.0", "platform":"flutter",
              "owner":"your@gmail.com", "counts":{...}, "attachments":n },
  "data": { cur, accounts, tx, cats, subs, profile, budgets, goals, debts, plans, lists, notif, + extra settings (filters etc.) } }
```
**Included:** everything the app stores in its database (the single `pesa_state` document): currency, accounts, transactions,
income/expense categories and subcategories, profile, budgets, goals, debts, planned payments, shopping lists, notification
settings and extra settings such as filters.
**Not included, on purpose:** PIN and fingerprint settings (security), theme (device preference), Google tokens and profile cache,
and attachment photos (separate files on the phone, up to 3 per record; the backup keeps their ids and the restore screen warns).
Keys named pin/password/token/secret are stripped before upload.

**Restore:** find backup > download > check (valid JSON, Pesa file, version not newer than the app, every list/map has the right
shape, belongs to the signed-in Google account, loads in a scratch copy) > show date, app version and counts > you confirm >
current data is saved to `pesa_before_restore.json` inside the app > data replaced. Nothing is changed before the check passes.
**Errors handled with plain messages:** no internet, timeouts, expired token (refreshed once automatically, then asks to sign in),
missing permission, Drive full, no backup found, damaged or newer-version backup, wrong Google account.
**Encryption:** not added. The file sits in your private app folder (visible to no one else, encrypted at rest and in transit by Google).
A key stored on the phone would add little, and a passphrase would stop the automatic background backup from working. It can be
added as an option later.

## Tests (Dart SDK only)
`dart test/logic_test.dart` (31), `dart test/backup_test.dart` (42: backup content, a fake Drive server, token refresh, errors,
duplicates, validation and restore safety).

## Login (stage 6)
Username and password accounts kept only on the phone (no server): register once, then you stay logged in until you tap
Log out in the profile sheet. Each account has its own data. Passwords are saved as salted, stretched SHA-256 hashes (never as text);
5 wrong tries lock that username for 30 seconds. Data that was on the phone before accounts existed moves into the first account you
register. Passwords cannot be recovered: "Forgot password?" offers to delete the account so you can register again and restore from Google Drive.
Google is now only for the Drive backup (profile icon > Connect Google Drive), not for signing in. One Drive backup exists per
Google account, so two Pesa accounts on one phone should use different Google accounts. Logging out also disconnects Google Drive.

## Amounts
Every money box shows thousands commas while you type (1,234,567.50); the number saved is the plain value.
Tests: `dart test/money_test.dart` (27) and `dart test/accounts_test.dart` (28).

## Debt return rate
A debt can have an optional return rate in percent (a flat percentage of the amount, for example 10 on 1,000,000 means 1,100,000 comes back).
The total shows on the debt card, in reports, net worth, reminders and the Swahili/English message; partial payments reduce what is
still expected and keep the rate. Test: `dart test/debt_rate_test.dart` (14).
