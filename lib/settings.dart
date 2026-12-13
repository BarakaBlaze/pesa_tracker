// Settings: appearance, currency, notifications, security, backup and export.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'kit.dart';
import 'kit2.dart';
import 'export.dart';
import 'lock.dart';
import 'model.dart';
import 'platform.dart';
import 'store.dart';
import 'cloud.dart';
import 'domain.dart';

Widget settingsRow(BuildContext context, String label, String sub, VoidCallback onTap, {Color? color, Widget? trailing}) {
  final t = Tk.of(context);
  return InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: color ?? t.ink)),
          Text(sub, style: TextStyle(fontSize: 12.5, color: t.mut)),
        ])),
        trailing ?? Icon(Icons.chevron_right, color: t.soft),
      ]),
    ),
  );
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.s, required this.mode, required this.onMode, required this.ls, required this.prefs});
  final SharedPreferences prefs;
  final Store s;
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onMode;
  final AppLockState ls;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController curC = TextEditingController(text: widget.s.cur);

  @override
  void dispose() {
    curC.dispose();
    super.dispose();
  }

  Future<void> _share(String name, List<int> bytes, String mime) async {
    final f = File('${Plat.cacheDir}/$name');
    await f.writeAsBytes(bytes);
    await Plat.shareFile(f.path, mime, name);
  }

  String get _stamp => ymd(DateTime.now());

  Future<void> _restoreText(String text) async {
    try {
      await widget.s.importJson(text);
      if (mounted) {
        curC.text = widget.s.cur;
        snack(context, 'Backup restored.');
      }
    } on FormatException catch (e) {
      if (mounted) snack(context, e.message);
    }
  }

  Future<void> _restoreDialog() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore from pasted text'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Paste the backup text here. This replaces all data in the app.'),
          const SizedBox(height: 12),
          TextField(controller: c, maxLines: 6, decoration: const InputDecoration(border: OutlineInputBorder(), hintText: '{"app":"pesa", ...')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () async {
              final d = await Clipboard.getData('text/plain');
              if (d?.text != null) c.text = d!.text!;
            },
            child: const Text('Paste'),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Restore')),
        ],
      ),
    );
    c.dispose();
    if (text != null && text.trim().isNotEmpty) await _restoreText(text);
  }

  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    final s = widget.s;
    Widget radio(String label, String sub, ThemeMode m) => settingsRow(context, label, sub, () => widget.onMode(m),
        trailing: Container(
          width: 20, height: 20,
          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: widget.mode == m ? brand : t.line, width: 2)),
          child: widget.mode == m ? Center(child: Container(width: 10, height: 10, decoration: const BoxDecoration(color: brand, shape: BoxShape.circle))) : null,
        ));
    Widget div() => Divider(height: 1, color: t.line);

    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
      const SectionTitle('Appearance'),
      PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
        radio('System', 'Follow your phone setting', ThemeMode.system), div(),
        radio('Light', 'Always light', ThemeMode.light), div(),
        radio('Dark', 'Always dark', ThemeMode.dark),
      ])),
      const SectionTitle('Currency'),
      PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Field(label: 'Currency label', controller: curC, hint: 'TSh'),
        const SizedBox(height: 10),
        FilledButton(onPressed: () async { await s.setCur(curC.text); if (mounted) snack(context, 'Saved.'); }, child: const Text('Save')),
      ])),
      const SectionTitle('Reminders and security'),
      PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
        settingsRow(context, 'Notifications', 'Which reminders you get and when', () => openSub(context, 'Notifications', NotificationsPage(s: s))), div(),
        settingsRow(context, 'Security', widget.ls.enabled ? 'PIN lock is on' : 'PIN or fingerprint lock', () => openSub(context, 'Security', SecurityPage(ls: widget.ls))),
      ])),
      const SectionTitle('Export'),
      PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
        settingsRow(context, 'Excel workbook (.xlsx)', 'One sheet per section, opens in Excel or Google Sheets', () => _share('pesa-$_stamp.xlsx', xlsxBytes(exportSheets(s)), 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')), div(),
        settingsRow(context, 'Backup file (.json)', 'Complete copy, best for restoring', () => _share('pesa-backup-$_stamp.json', utf8.encode(s.exportJson()), 'application/json')), div(),
        settingsRow(context, 'Transactions (.csv)', 'Only your transactions', () => _share('pesa-transactions-$_stamp.csv', utf8.encode(txCsv(s)), 'text/csv')),
      ])),
      const SectionTitle('Restore'),
      PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
        settingsRow(context, 'Google Drive backup', 'Sign in, back up now, automatic backup', () => openSub(context, 'Google Drive backup', CloudPage(s: s, prefs: widget.prefs))), div(),
        settingsRow(context, 'Restore from a backup file', 'Pick a .json backup from this app or the web app', () async {
          final text = await Plat.pickText();
          if (text == null || !mounted) return;
          if (await confirmDialog(context, 'Replace all data?', 'Everything in the app will be replaced by the backup.', yes: 'Restore')) await _restoreText(text);
        }), div(),
        settingsRow(context, 'Restore from pasted text', 'Paste a backup you copied', _restoreDialog), div(),
        settingsRow(context, 'Copy backup text', 'Copies all your data to the clipboard', () async {
          await Clipboard.setData(ClipboardData(text: s.exportJson()));
          if (mounted) snack(context, 'Backup copied. Paste it somewhere safe.');
        }), div(),
        settingsRow(context, 'Erase all data', 'Deletes everything on this phone', () async {
          if (await confirmDialog(context, 'Erase all data?', 'All accounts and records on this phone will be deleted.', yes: 'Erase')) {
            await s.eraseAll();
            if (mounted) snack(context, 'All data erased.');
          }
        }, color: t.exp),
      ])),
      Text('Attached images are stored on this phone and are not part of backups.', style: TextStyle(fontSize: 12.5, color: t.mut)),
    ]);
  }
}

// ============================ NOTIFICATIONS ============================
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, required this.s});
  final Store s;
  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  bool allowed = true;

  @override
  void initState() {
    super.initState();
    Plat.notifEnabled().then((v) {
      if (mounted) setState(() => allowed = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return StoreBuilder(
      store: s,
      builder: (context) {
        final t = Tk.of(context);
        final c = s.notifCfg;
        Future<void> set(String k, Object v) async {
          s.notif[k] = v;
          await s.commit();
        }
        Widget sw(String label, String sub, String key, bool v) => settingsRow(context, label, sub, () => set(key, !v), trailing: Switch(value: v, onChanged: (x) => set(key, x)));
        Widget div() => Divider(height: 1, color: t.line);
        return ListView(padding: const EdgeInsets.all(16), children: [
          if (!allowed)
            PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Notifications are turned off for this app.', style: TextStyle(fontWeight: FontWeight.w600, color: t.exp)),
              const SizedBox(height: 4),
              Text('Allow them so reminders can reach you when the app is closed.', style: TextStyle(fontSize: 13, color: t.mut)),
              gap12,
              FilledButton(onPressed: () async {
                final ok = await Plat.notifPermission();
                if (mounted) setState(() => allowed = ok);
                if (!ok && mounted) snack(context, 'Turn notifications on for Pesa in the phone settings.');
              }, child: const Text('Allow notifications')),
            ])),
          PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
            sw('Money owed to me', 'Reminders to ask people to pay back by their promised date', 'collect', c.collect), div(),
            sw('Money I owe', 'Reminders for debts you have to pay', 'pay', c.pay), div(),
            sw('Planned payments', 'Before each payment is due (days are set on each payment)', 'plan', c.plan), div(),
            sw('Budget alerts', 'When a category reaches your alert level', 'budget', c.budget),
          ])),
          PCard(child: Column(children: [
            SelectField(label: 'Remind me about debts this long before the date', value: c.lead == 0 ? 'On the day' : '${c.lead} day${c.lead > 1 ? 's' : ''}', onTap: () async {
              final r = await pickOne(context, 'Remind me', [for (final d in [0, 1, 2, 3, 5, 7]) MapEntry('$d', d == 0 ? 'On the day' : '$d day${d > 1 ? 's' : ''}')], current: '${c.lead}');
              if (r != null) await set('lead', int.parse(r));
            }),
            gap12,
            SelectField(label: 'Budget alert level', value: '${c.pct}% of the limit used', onTap: () async {
              final r = await pickOne(context, 'Alert level', [for (final d in [70, 80, 90, 100]) MapEntry('$d', '$d% of the limit used')], current: '${c.pct}');
              if (r != null) await set('pct', int.parse(r));
            }),
          ])),
          Text('Reminders arrive at 9:00 in the morning, even when the app is closed, and are set again after the phone restarts.', style: TextStyle(fontSize: 12.5, color: t.mut)),
        ]);
      },
    );
  }
}
