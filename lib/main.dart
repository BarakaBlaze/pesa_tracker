import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'accounts.dart';
import 'auth_ui.dart';
import 'cloud.dart';
import 'google_auth.dart';
import 'domain.dart';
import 'kit.dart';
import 'kit2.dart';
import 'lock.dart';
import 'pages.dart';
import 'pages2.dart';
import 'platform.dart';
import 'reports_ui.dart';
import 'settings.dart';
import 'shop.dart';
import 'sheets.dart';
import 'store.dart';

class PrefsKV implements KV {
  PrefsKV(this.prefs);
  final SharedPreferences prefs;
  @override
  String? get(String k) => prefs.getString(k);
  @override
  Future<void> set(String k, String v) async {
    await prefs.setString(k, v);
  }

  @override
  Future<void> remove(String k) async {
    await prefs.remove(k);
  }
}

class ThemeController extends ChangeNotifier {
  ThemeController(this.prefs) {
    final m = prefs.getString('pesa_theme');
    mode = m == 'light' ? ThemeMode.light : (m == 'dark' ? ThemeMode.dark : ThemeMode.system);
  }
  final SharedPreferences prefs;
  ThemeMode mode = ThemeMode.system;
  Future<void> set(ThemeMode m) async {
    mode = m;
    notifyListeners();
    await prefs.setString('pesa_theme', m == ThemeMode.light ? 'light' : (m == ThemeMode.dark ? 'dark' : 'system'));
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _start();
  } catch (e, st) {
    runApp(MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: SelectableText('Pesa could not start.\n\n$e\n\n$st'),
          ),
        ),
      ),
    ));
  }
}

Future<void> _start() async {
  final prefs = await SharedPreferences.getInstance();
  await Plat.init();
  final kv = PrefsKV(prefs);
  final accounts = Accounts(kv)..load();
  final persist = KeyedPersist(kv);
  final store = Store(persist); // loaded by the login gate once someone is logged in
  final ls = AppLockState(prefs);
  final tc = ThemeController(prefs);
  // Re-schedule the phone reminders whenever the data changes (and once at start).
  Timer? nt;
  void sched() {
    nt?.cancel();
    nt = Timer(const Duration(seconds: 2), () => Plat.schedule(store.notifSchedule(DateTime.now())));
  }
  store.addListener(sched);
  sched();
  Cloud.keepFile(store);
  unawaited(GoogleAuth.instance.init(prefs)); // restores the previous Google login silently
  runApp(PesaApp(store: store, theme: tc, ls: ls, prefs: prefs, accounts: accounts, persist: persist));
}

class PesaApp extends StatelessWidget {
  const PesaApp({super.key, required this.store, required this.theme, required this.ls, required this.prefs, required this.accounts, required this.persist});
  final Accounts accounts;
  final KeyedPersist persist;
  final Store store;
  final ThemeController theme;
  final AppLockState ls;
  final SharedPreferences prefs;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: theme,
        builder: (context, _) => MaterialApp(
          title: 'Pesa',
          debugShowCheckedModeBanner: false,
          themeMode: theme.mode,
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          home: Intro(
            child: AuthGate(
              accounts: accounts,
              store: store,
              persist: persist,
              prefs: prefs,
              child: LockGate(
                ls: ls,
                onForgot: () async {
                  await ls.removePin();
                  await store.eraseAll();
                },
                child: Shell(store: store, tc: theme, ls: ls, prefs: prefs, accounts: accounts),
              ),
            ),
          ),
        ),
      );
}

// ---------- animated app-name intro ----------
class Intro extends StatefulWidget {
  const Intro({super.key, required this.child});
  final Widget child;
  @override
  State<Intro> createState() => _IntroState();
}

class _IntroState extends State<Intro> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2300));
  bool done = false;

  @override
  void initState() {
    super.initState();
    c.forward().whenComplete(() {
      if (mounted) setState(() => done = true);
    });
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (done) return widget.child;
    final t = Tk.of(context);
    const letters = ['P', 'e', 's', 'a'];
    return Stack(children: [
      widget.child,
      Positioned.fill(
        child: GestureDetector(
          onTap: () => c.animateTo(1.0, duration: const Duration(milliseconds: 300)),
          child: AnimatedBuilder(
            animation: c,
            builder: (context, _) {
              final fade = 1.0 - Curves.easeIn.transform(((c.value - 0.82) / 0.18).clamp(0.0, 1.0));
              final bar = Curves.easeInOut.transform(((c.value - 0.4) / 0.3).clamp(0.0, 1.0));
              return Opacity(
                opacity: fade,
                child: Container(
                  color: t.bg,
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < letters.length; i++)
                        Builder(builder: (context) {
                          final p = Curves.easeOutCubic.transform(((c.value - (0.06 + 0.055 * i)) / 0.26).clamp(0.0, 1.0));
                          return Opacity(
                            opacity: p,
                            child: Transform.translate(
                              offset: Offset(0, 16 * (1 - p)),
                              child: Text(letters[i], style: TextStyle(fontSize: 56, fontWeight: FontWeight.w700, color: i == 0 ? brand : t.ink, decoration: TextDecoration.none)),
                            ),
                          );
                        }),
                    ]),
                    const SizedBox(height: 12),
                    Container(width: 64 * bar, height: 3, decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(2))),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    ]);
  }
}

// ---------- main shell with the floating pill navigation ----------
class Shell extends StatefulWidget {
  const Shell({super.key, required this.store, required this.tc, required this.ls, required this.prefs, required this.accounts});
  final Accounts accounts;
  final Store store;
  final ThemeController tc;
  final AppLockState ls;
  final SharedPreferences prefs;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;

  @override
  void initState() {
    super.initState();
    // Ask once for permission to show reminders.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.prefs.getBool('asked_notif') != true) {
        await widget.prefs.setBool('asked_notif', true);
        await Plat.notifPermission();
      }
    });
  }

  void _profile() {
    final s = widget.store;
    final t = Tk.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.card,
      shape: sheetShape,
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: AnimatedBuilder(
            animation: GoogleAuth.instance,
            builder: (context, _) {
              final me = GoogleAuth.instance.profile;
              final user = widget.accounts.current?.name ?? '';
              final localName = user.isNotEmpty ? user : '${s.profile['name'] ?? ''}'.trim();
              Widget row(IconData ic, String title, String sub, VoidCallback onTap) => InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: onTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                      child: Row(children: [
                        Container(width: 38, height: 38, decoration: BoxDecoration(color: t.hov, borderRadius: BorderRadius.circular(10)), child: Icon(ic, size: 20, color: t.mut)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink)),
                            Text(sub, style: TextStyle(fontSize: 12.5, color: t.mut)),
                          ]),
                        ),
                        Icon(Icons.chevron_right, color: t.soft),
                      ]),
                    ),
                  );
              return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  ProfileAvatar(me, size: 56, fallbackName: localName),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(localName.isEmpty ? (me?.name ?? 'Your profile') : localName, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: t.ink)),
                      Text(me == null ? 'Google Drive: not connected' : 'Google Drive: ${me.email}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: t.mut)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 12),
                Divider(height: 1, color: t.line),
                row(Icons.cloud_outlined, 'Google Drive backup', me == null ? 'Sign in to back up and restore' : 'Back up, restore, automatic backup', () {
                  Navigator.pop(ctx);
                  openSub(context, 'Google Drive backup', CloudPage(s: s, prefs: widget.prefs));
                }),
                if (user.isNotEmpty) row(Icons.lock_outline, 'Change password', 'For the account "$user"', () => changePasswordDialog(context, widget.accounts)),
                row(Icons.settings_outlined, 'Settings', 'Theme, currency, lock, export', () {
                  Navigator.pop(ctx);
                  openSub(context, 'Settings', AnimatedBuilder(animation: widget.tc, builder: (context, _) => SettingsPage(s: s, mode: widget.tc.mode, onMode: widget.tc.set, ls: widget.ls, prefs: widget.prefs)));
                }),
                const SizedBox(height: 8),
                if (me == null)
                  FilledButton.icon(
                    onPressed: () async {
                      try {
                        final p = await GoogleAuth.instance.signIn();
                        if (p != null && context.mounted) snack(context, 'Signed in as ${p.email}');
                      } catch (e) {
                        if (context.mounted) snack(context, '$e');
                      }
                    },
                    icon: const Icon(Icons.login),
                    label: const Text('Connect Google Drive'),
                  )
                else
                  OutlinedButton(
                    onPressed: () async {
                      final ok = await confirmDialog(context, 'Disconnect Google Drive?', 'Automatic backup will stop. Your data on this phone stays.', yes: 'Disconnect');
                      if (ok) {
                        await Cloud.setAuto('off');
                        await GoogleAuth.instance.signOut();
                      }
                    },
                    child: const Text('Disconnect Google Drive'),
                  ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () async {
                    final ok = await confirmDialog(context, 'Log out?', 'You will need your username and password to come back. Google Drive is disconnected too, so the next person on this phone cannot reach your backup.', yes: 'Log out');
                    if (!ok) return;
                    if (ctx.mounted) Navigator.pop(ctx);
                    await Cloud.setAuto('off');
                    await GoogleAuth.instance.signOut();
                    await widget.accounts.logout();
                  },
                  icon: Icon(Icons.logout, color: t.exp),
                  label: Text('Log out', style: TextStyle(color: t.exp)),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }

  void _more() {
    final s = widget.store;
    final t = Tk.of(context);
    final items = <(String, String, IconData, Widget Function())>[
      ('Shopping', 'Lists and prices', Icons.shopping_bag_outlined, () => ShoppingPage(s: s)),
      ('Planned', 'Recurring payments', Icons.calendar_month_outlined, () => PlansPage(s: s)),
      ('Goals', 'Savings targets', Icons.flag_outlined, () => GoalsPage(s: s)),
      ('Debts', 'Lent and borrowed', Icons.swap_horiz, () => DebtsPage(s: s)),
      ('Reminders', 'Due and overdue', Icons.notifications_none, () => RemindersPage(s: s)),
      ('Records', 'Every transaction', Icons.receipt_long_outlined, () => RecordsPage(s: s)),
      ('Accounts', 'Cash, bank, mobile money', Icons.account_balance_wallet_outlined, () => AccountsPage(s: s)),
      ('Settings', 'Theme, lock, backup', Icons.settings_outlined, () => AnimatedBuilder(animation: widget.tc, builder: (context, _) => SettingsPage(s: s, mode: widget.tc.mode, onMode: widget.tc.set, ls: widget.ls, prefs: widget.prefs))),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.card,
      shape: sheetShape,
      isScrollControlled: true, // lets the sheet use the height it needs (default is only about half the screen)
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('More', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: t.ink)),
            const SizedBox(height: 14),
            LayoutBuilder(builder: (context, c) {
              final w = (c.maxWidth - 10) / 2;
              return Wrap(spacing: 10, runSpacing: 10, children: [
                for (final it in items)
                  SizedBox(
                    width: w,
                    child: PCard(
                      margin: EdgeInsets.zero,
                      padding: const EdgeInsets.all(12),
                      onTap: () {
                        Navigator.pop(ctx);
                        openSub(context, it.$1, it.$4());
                      },
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(width: 34, height: 34, decoration: BoxDecoration(color: t.hov, borderRadius: BorderRadius.circular(8)), child: Icon(it.$3, size: 18, color: t.mut)),
                        const SizedBox(height: 8),
                        Text(it.$1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: t.ink)),
                        Text(it.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: t.mut)),
                      ]),
                    ),
                  ),
              ]);
            }),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    final s = widget.store;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Stack(children: [
        Column(children: [
          SafeArea(
            bottom: false,
            child: Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(color: t.card, border: Border(bottom: BorderSide(color: t.line))),
              child: Row(children: [
                Text('Pesa', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: t.ink)),
                const Spacer(),
                IconButton(
                  tooltip: 'Switch light or dark mode',
                  onPressed: () => widget.tc.set(dark ? ThemeMode.light : ThemeMode.dark),
                  icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: t.ink),
                ),
                StoreBuilder(
                  store: s,
                  builder: (context) {
                    final n = s.reminders(DateTime.now()).length;
                    return Stack(clipBehavior: Clip.none, children: [
                      IconButton(tooltip: 'Reminders', onPressed: () => openSub(context, 'Reminders', RemindersPage(s: s)), icon: Icon(Icons.notifications_none, color: t.ink)),
                      if (n > 0)
                        Positioned(
                          right: 4,
                          top: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(color: t.exp, borderRadius: BorderRadius.circular(99)),
                            child: Text('$n', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
                          ),
                        ),
                    ]);
                  },
                ),
                const SizedBox(width: 4),
                AnimatedBuilder(
                  animation: GoogleAuth.instance,
                  builder: (context, _) => InkResponse(
                    onTap: _profile,
                    radius: 24,
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: ProfileAvatar(GoogleAuth.instance.profile, size: 32, fallbackName: '${s.profile['name'] ?? ''}'),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          Expanded(child: IndexedStack(index: i, children: [HomePage(s: s), BudgetPage(s: s), ReportsPage(s: s)])),
        ]),
        Positioned(left: 0, right: 0, bottom: 0, child: PillNav(index: i, onTap: (v) => setState(() => i = v), onMore: _more, onAdd: () => showTxSheet(context, s))),
      ]),
    );
  }
}

class PillNav extends StatelessWidget {
  const PillNav({super.key, required this.index, required this.onTap, required this.onMore, required this.onAdd});
  final int index;
  final ValueChanged<int> onTap;
  final VoidCallback onMore, onAdd;

  Widget _item(BuildContext context, IconData icon, String label, bool on, VoidCallback f) {
    final t = Tk.of(context);
    return Expanded(
      child: InkWell(
        onTap: f,
        borderRadius: BorderRadius.circular(24),
        child: SizedBox(
          height: 64,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 22, color: on ? t.acc : t.mut),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? t.acc : t.mut)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: SizedBox(
          height: 78,
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
            Container(
              height: 64,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: t.card,
                borderRadius: BorderRadius.circular(32),
                border: Border.all(color: t.line),
                boxShadow: const [BoxShadow(color: Color(0x1F101828), blurRadius: 24, offset: Offset(0, 6))],
              ),
              child: Row(children: [
                _item(context, Icons.home_outlined, 'Home', index == 0, () => onTap(0)),
                _item(context, Icons.pie_chart_outline, 'Budget', index == 1, () => onTap(1)),
                const SizedBox(width: 72),
                _item(context, Icons.bar_chart, 'Reports', index == 2, () => onTap(2)),
                _item(context, Icons.more_horiz, 'More', false, onMore),
              ]),
            ),
            Positioned(
              top: 0,
              child: GestureDetector(
                onTap: onAdd,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: t.card, width: 4),
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7B4DF0), Color(0xFF5A35D8)]),
                    boxShadow: const [BoxShadow(color: Color(0x66673DE6), blurRadius: 16, offset: Offset(0, 6))],
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 28),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
