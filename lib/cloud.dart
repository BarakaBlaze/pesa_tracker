// Google Drive backup and restore: screen, progress and the glue between sign-in, Drive and the backup file.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'backup.dart';
import 'drive.dart';
import 'google_auth.dart';
import 'kit.dart';
import 'kit2.dart';
import 'platform.dart';
import 'settings.dart';
import 'store.dart';

/// The Android side (WorkManager) only schedules the automatic backup and uploads the private copy that [keepFile] writes.
class Cloud {
  static const MethodChannel _ch = MethodChannel('pesa/platform');

  static Future<void> setAuto(String freq) async {
    try {
      await _ch.invokeMethod<void>('gAuto', {'freq': freq});
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> status() async {
    try {
      return (await _ch.invokeMapMethod<String, dynamic>('gStatus')) ?? {};
    } catch (_) {
      return {};
    }
  }

  /// Keeps a current copy of the backup in the app's private folder for the background job.
  /// With no records the file is removed, so an empty app can never overwrite a good backup.
  static void keepFile(Store s) {
    Timer? t;
    Future<void> write() async {
      if (Plat.filesDir.isEmpty) return;
      final f = File('${Plat.filesDir}/pesa_backup.json');
      try {
        if (s.tx.isEmpty) {
          if (await f.exists()) await f.delete();
        } else {
          await f.writeAsString(buildBackup(s, owner: GoogleAuth.instance.profile?.email ?? ''), flush: true);
        }
      } catch (_) {}
    }

    void later() {
      t?.cancel();
      t = Timer(const Duration(seconds: 3), write);
    }

    s.addListener(later);
    GoogleAuth.instance.addListener(later);
    later();
  }
}

enum BackupPhase { idle, authorizing, uploading, checking, downloading, validating, restoring }

String _when(DateTime? d) {
  if (d == null) return 'Never';
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

class Prepared {
  Prepared(this.raw, this.info);
  final String raw;
  final BackupInfo info;
}

/// Runs backups and restores and tells the screen what is happening.
class BackupController extends ChangeNotifier {
  BackupController(this.store, this.prefs) : lastBackup = _ms(prefs.getInt('drive_last_ok'));
  final Store store;
  final SharedPreferences prefs;

  BackupPhase phase = BackupPhase.idle;
  String message = '';
  bool isError = false;
  DateTime? lastBackup;
  DateTime? remoteTime; // when the backup in Drive was last changed (null: none found or not checked)
  bool remoteChecked = false;

  static DateTime? _ms(int? v) => v == null || v == 0 ? null : DateTime.fromMillisecondsSinceEpoch(v);
  bool get busy => phase != BackupPhase.idle;

  DriveClient get _drive => DriveClient(({bool refresh = false}) => GoogleAuth.instance.driveToken(refresh: refresh));

  String get phaseText {
    switch (phase) {
      case BackupPhase.authorizing:
        return 'Waiting for Google permission…';
      case BackupPhase.uploading:
        return 'Uploading your backup…';
      case BackupPhase.checking:
        return 'Looking for your backup…';
      case BackupPhase.downloading:
        return 'Downloading your backup…';
      case BackupPhase.validating:
        return 'Checking the backup is complete…';
      case BackupPhase.restoring:
        return 'Restoring your data…';
      case BackupPhase.idle:
        return message;
    }
  }

  void _set(BackupPhase p) {
    phase = p;
    if (p != BackupPhase.idle) {
      message = '';
      isError = false;
    }
    notifyListeners();
  }

  void _done(String msg, {bool error = false}) {
    phase = BackupPhase.idle;
    message = msg;
    isError = error;
    notifyListeners();
  }

  String _text(Object e) => e is DriveError ? e.message : (e is BackupException ? e.message : '$e');

  /// Asks Google for Drive access (needed before automatic backup can run in the background).
  Future<bool> ensureAccess() async {
    _set(BackupPhase.authorizing);
    try {
      await GoogleAuth.instance.driveToken();
      _done('Google Drive access is allowed.');
      return true;
    } catch (e) {
      _done(_text(e), error: true);
      return false;
    }
  }

  /// Quiet look at what is in Drive (shown on the screen). Errors only show as a short note.
  Future<void> checkRemote() async {
    if (busy || GoogleAuth.instance.profile == null) return;
    try {
      final tok = await _silentToken();
      if (tok == null) return;
      final f = await _drive.find();
      remoteTime = f?.modified;
      remoteChecked = true;
      notifyListeners();
    } catch (_) {}
  }

  Future<String?> _silentToken() async {
    try {
      return await GoogleAuth.instance.driveToken();
    } catch (_) {
      return null;
    }
  }

  /// Manual "Back up now".
  Future<void> backupNow() async {
    final me = GoogleAuth.instance.profile;
    if (me == null) return _done('Connect Google Drive first.', error: true);
    if (store.tx.isEmpty) {
      return _done('There are no records yet, so there is nothing to back up. (This also protects an existing backup from being replaced by an empty one.)', error: true);
    }
    try {
      _set(BackupPhase.authorizing);
      await GoogleAuth.instance.driveToken();
      _set(BackupPhase.uploading);
      final f = await _drive.save(buildBackup(store, owner: me.email));
      final now = DateTime.now();
      lastBackup = now;
      remoteTime = f.modified ?? now;
      remoteChecked = true;
      await prefs.setInt('drive_last_ok', now.millisecondsSinceEpoch);
      _done('Backup complete: ${store.tx.length} records saved to Google Drive.');
    } catch (e) {
      _done(_text(e), error: true);
    }
  }

  /// Steps 1 to 3 of a restore: find, download and completely check the backup. Nothing local changes here.
  Future<Prepared?> prepareRestore() async {
    final me = GoogleAuth.instance.profile;
    if (me == null) {
      _done('Connect Google Drive first.', error: true);
      return null;
    }
    try {
      _set(BackupPhase.authorizing);
      await GoogleAuth.instance.driveToken();
      _set(BackupPhase.checking);
      final f = await _drive.find();
      if (f == null) {
        remoteTime = null;
        remoteChecked = true;
        _done('No backup was found in ${me.email}. Make a backup first.', error: true);
        return null;
      }
      _set(BackupPhase.downloading);
      final raw = await _drive.download(f.id);
      _set(BackupPhase.validating);
      final info = inspectBackup(raw, expectOwner: me.email);
      phase = BackupPhase.idle;
      notifyListeners();
      return Prepared(raw, info);
    } catch (e) {
      _done(_text(e), error: true);
      return null;
    }
  }

  /// Step 4: replace the local data with the already checked backup. The old data is first saved as a safety copy.
  Future<bool> applyRestore(Prepared p) async {
    try {
      _set(BackupPhase.restoring);
      await restoreBackup(store, p.raw, expectOwner: GoogleAuth.instance.profile?.email, saveSafetyCopy: (cur) async {
        if (Plat.filesDir.isNotEmpty) await File('${Plat.filesDir}/pesa_before_restore.json').writeAsString(cur, flush: true);
      });
      _done('Restored ${p.info.records} records from the backup of ${_when(p.info.created)}.');
      return true;
    } catch (e) {
      _done(_text(e), error: true);
      return false;
    }
  }
}

/// The whole restore: check the backup, show what it contains, ask, then replace the data.
Future<bool> runRestore(BuildContext context, BackupController c) async {
  final p = await c.prepareRestore();
  if (p == null || !context.mounted) return false;
  final i = p.info;
  final lines = <String>[
    'Made: ${_when(i.created)}',
    'App version: ${i.appVersion}',
    '${i.counts['transactions']} records, ${i.counts['accounts']} accounts, ${i.counts['goals']} goals, ${i.counts['debts']} debts, ${i.counts['plannedPayments']} planned payments, ${i.counts['shoppingLists']} shopping lists',
    if (i.attachments > 0) '${i.attachments} attached photos are not in Drive backups; they only exist on the phone that took them.',
    '',
    c.store.tx.isEmpty ? 'This phone has no records yet.' : 'This replaces the ${c.store.tx.length} records on this phone. A safety copy of your current data is saved first.',
  ];
  final ok = await confirmDialog(context, 'Restore this backup?', lines.join('\n'), yes: 'Restore');
  if (!ok || !context.mounted) return false;
  final done = await c.applyRestore(p);
  if (context.mounted) snack(context, c.message);
  return done;
}

class CloudPage extends StatefulWidget {
  const CloudPage({super.key, required this.s, required this.prefs});
  final Store s;
  final SharedPreferences prefs;
  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  late final BackupController c = BackupController(widget.s, widget.prefs);
  Map<String, dynamic> st = {};
  bool signing = false;

  @override
  void initState() {
    super.initState();
    GoogleAuth.instance.addListener(_changed);
    c.addListener(_changed);
    _load();
    c.checkRemote();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    GoogleAuth.instance.removeListener(_changed);
    c.removeListener(_changed);
    c.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final m = await Cloud.status();
    if (mounted) setState(() => st = m);
  }

  Future<void> _signIn() async {
    setState(() => signing = true);
    try {
      final p = await GoogleAuth.instance.signIn();
      if (p != null && mounted) {
        snack(context, 'Signed in as ${p.email}');
        c.checkRemote();
      }
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
    if (mounted) setState(() => signing = false);
  }

  Future<void> _setAuto(String freq) async {
    if (freq != 'off' && !await c.ensureAccess()) return;
    await Cloud.setAuto(freq);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    final me = GoogleAuth.instance.profile;
    final freq = (st['freq'] as String?) ?? 'off';
    final nativeOk = (st['lastOk'] as num?)?.toInt() ?? 0;
    final lastErr = (st['lastErr'] as String?) ?? '';
    DateTime? last = c.lastBackup;
    if (nativeOk > 0) {
      final n = DateTime.fromMillisecondsSinceEpoch(nativeOk);
      if (last == null || n.isAfter(last)) last = n;
    }
    Widget div() => Divider(height: 1, color: t.line);
    final labels = {'off': 'Off', 'daily': 'Daily', 'weekly': 'Weekly', 'monthly': 'Monthly'};
    final busy = c.busy || signing;
    return ListView(padding: const EdgeInsets.all(16), children: [
      PCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (me == null) ...[
            const Text('Google Drive not connected', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const SizedBox(height: 4),
            Text('Connect a Google account to keep a private backup in your own Google Drive. Only Pesa can see it. This is only for backup, not for logging in.', style: TextStyle(fontSize: 13, color: t.mut)),
            gap12,
            FilledButton.icon(onPressed: busy ? null : _signIn, icon: const Icon(Icons.login), label: const Text('Connect Google Drive')),
          ] else ...[
            Row(children: [
              ProfileAvatar(me),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(me.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  Text(me.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: t.mut)),
                ]),
              ),
            ]),
            gap12,
            OutlinedButton(
              onPressed: busy
                  ? null
                  : () async {
                      final ok = await confirmDialog(context, 'Disconnect Google Drive?', 'Automatic backup will stop. Your data on this phone stays.', yes: 'Disconnect');
                      if (ok) {
                        await Cloud.setAuto('off');
                        await GoogleAuth.instance.signOut();
                        await _load();
                      }
                    },
              child: const Text('Disconnect'),
            ),
          ],
        ]),
      ),
      if (me != null) ...[
        const SizedBox(height: 12),
        PCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Backup status', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink)),
            const SizedBox(height: 8),
            _kv(t, 'Last backup from this phone', _when(last)),
            _kv(t, 'Backup in Google Drive', !c.remoteChecked ? 'Checking…' : (c.remoteTime == null ? 'None yet' : _when(c.remoteTime))),
            if (c.busy) ...[
              const SizedBox(height: 8),
              Row(children: [
                const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 10),
                Expanded(child: Text(c.phaseText, style: TextStyle(color: t.ink))),
              ]),
            ] else if (c.message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(c.isError ? Icons.error_outline : Icons.check_circle_outline, size: 18, color: c.isError ? t.exp : t.inc),
                const SizedBox(width: 8),
                Expanded(child: Text(c.message, style: TextStyle(fontSize: 13, color: c.isError ? t.exp : t.ink))),
              ]),
            ],
            gap12,
            FilledButton.icon(onPressed: busy ? null : c.backupNow, icon: const Icon(Icons.cloud_upload_outlined), label: const Text('Back up now')),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      await runRestore(context, c);
                      c.checkRemote();
                    },
              icon: const Icon(Icons.cloud_download_outlined),
              label: const Text('Restore backup'),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        PCard(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 4), child: Text('Automatic backup', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink))),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Runs by itself in the background when the phone has internet, even if the app is closed. Google asks for Drive access once when you switch it on.', style: TextStyle(fontSize: 13, color: t.mut)),
            ),
            for (final k in labels.keys)
              RadioListTile<String>(value: k, groupValue: freq, title: Text(labels[k]!), onChanged: busy ? null : (v) => _setAuto(v!)),
            if (lastErr.isNotEmpty)
              Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text('Last automatic backup problem: $lastErr', style: TextStyle(fontSize: 12, color: t.exp))),
          ]),
        ),
        const SizedBox(height: 12),
        Text(
          'The backup holds all your records, accounts, categories, budgets, goals, debts, planned payments, shopping lists, notification settings and profile. '
          'It does not contain your PIN or any password, and it only uses the hidden Pesa folder in your Drive. '
          'Photos attached to records stay on the phone.',
          style: TextStyle(fontSize: 12, color: t.mut),
        ),
      ],
    ]);
  }

  Widget _kv(Tk t, String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: TextStyle(fontSize: 13, color: t.mut)),
          Text(v, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.ink)),
        ]),
      );
}

/// Round picture of the signed-in Google account (initial letter if there is no picture; person icon if signed out).
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar(this.p, {super.key, this.size = 48, this.fallbackName = ''});
  final GoogleProfile? p;
  final double size;
  final String fallbackName;
  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    final name = p?.name ?? fallbackName;
    final Widget inner = name.trim().isEmpty
        ? Icon(Icons.person_outline, size: size * 0.55, color: t.acc)
        : Text(name.trim().characters.first.toUpperCase(), style: TextStyle(fontWeight: FontWeight.w700, fontSize: size * 0.42, color: t.acc));
    final url = p?.photoUrl;
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: t.accL,
      child: url == null
          ? inner
          : ClipOval(child: Image.network(url, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, __, ___) => inner)),
    );
  }
}
