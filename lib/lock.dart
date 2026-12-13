// App lock: PIN (stored as a salted hash) and fingerprint, with auto-lock when the app is left.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'kit.dart';
import 'kit2.dart';
import 'model.dart';
import 'platform.dart';
import 'sha256.dart';

class AppLockState extends ChangeNotifier {
  AppLockState(this.prefs) {
    _hash = prefs.getString('lock_hash') ?? '';
    _salt = prefs.getString('lock_salt') ?? '';
    bio = prefs.getBool('lock_bio') ?? false;
    delay = prefs.getInt('lock_delay') ?? 1;
    locked = _hash.isNotEmpty;
  }
  final SharedPreferences prefs;
  String _hash = '', _salt = '';
  bool bio = false, locked = false;
  int delay = 1; // minutes; 0 = immediately

  bool get enabled => _hash.isNotEmpty;
  bool check(String pin) => sha256Hex('$_salt:$pin') == _hash;

  Future<void> setPin(String pin) async {
    _salt = uid() + uid();
    _hash = sha256Hex('$_salt:$pin');
    await prefs.setString('lock_hash', _hash);
    await prefs.setString('lock_salt', _salt);
    notifyListeners();
  }

  Future<void> removePin() async {
    _hash = '';
    _salt = '';
    bio = false;
    locked = false;
    await prefs.remove('lock_hash');
    await prefs.remove('lock_salt');
    await prefs.setBool('lock_bio', false);
    notifyListeners();
  }

  Future<void> setBio(bool v) async {
    bio = v;
    await prefs.setBool('lock_bio', v);
    notifyListeners();
  }

  Future<void> setDelay(int m) async {
    delay = m;
    await prefs.setInt('lock_delay', m);
    notifyListeners();
  }

  void lock() {
    if (enabled && !locked) {
      locked = true;
      notifyListeners();
    }
  }

  void unlock() {
    if (locked) {
      locked = false;
      notifyListeners();
    }
  }
}

class LockGate extends StatefulWidget {
  const LockGate({super.key, required this.ls, required this.child, required this.onForgot});
  final AppLockState ls;
  final Widget child;
  final Future<void> Function() onForgot;
  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  DateTime? _paused;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _paused = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final p = _paused;
      _paused = null;
      if (p != null && widget.ls.enabled && DateTime.now().difference(p).inSeconds >= widget.ls.delay * 60) widget.ls.lock();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.ls,
        builder: (context, _) => Stack(children: [
          widget.child,
          if (widget.ls.locked) Positioned.fill(child: PinScreen(ls: widget.ls, onForgot: widget.onForgot)),
        ]),
      );
}

class PinScreen extends StatefulWidget {
  const PinScreen({super.key, required this.ls, required this.onForgot});
  final AppLockState ls;
  final Future<void> Function() onForgot;
  @override
  State<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends State<PinScreen> {
  final TextEditingController c = TextEditingController();
  String err = '';
  int fails = 0;
  DateTime? until;

  @override
  void initState() {
    super.initState();
    if (widget.ls.bio) WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  Future<void> _bio() async {
    if (!await Plat.bioAvailable()) return;
    if (await Plat.bioAuth('Unlock Pesa')) widget.ls.unlock();
  }

  void _try() {
    if (until != null && DateTime.now().isBefore(until!)) {
      setState(() => err = 'Too many attempts. Wait 30 seconds.');
      return;
    }
    if (widget.ls.check(c.text.trim())) {
      c.clear();
      widget.ls.unlock();
    } else {
      fails++;
      if (fails >= 5) {
        until = DateTime.now().add(const Duration(seconds: 30));
        fails = 0;
      }
      c.clear();
      setState(() => err = 'Wrong PIN. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    return Material(
      color: t.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Pesa', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, color: t.ink)),
              const SizedBox(height: 6),
              Text('Enter your PIN', style: TextStyle(color: t.mut)),
              const SizedBox(height: 20),
              SizedBox(
                width: 260,
                child: TextField(
                  controller: c,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  autofocus: !widget.ls.bio,
                  onSubmitted: (_) => _try(),
                  style: TextStyle(fontSize: 22, letterSpacing: 6, color: t.ink),
                  decoration: InputDecoration(counterText: '', filled: true, fillColor: t.card, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: t.line))),
                ),
              ),
              if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err, style: TextStyle(color: t.exp, fontSize: 13))),
              const SizedBox(height: 12),
              SizedBox(width: 260, child: FilledButton(onPressed: _try, style: FilledButton.styleFrom(minimumSize: const Size(0, 46)), child: const Text('Unlock'))),
              if (widget.ls.bio) TextButton.icon(onPressed: _bio, icon: const Icon(Icons.fingerprint), label: const Text('Use fingerprint')),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () async {
                  if (await confirmDialog(context, 'Erase everything?', 'If you forgot your PIN, the only way in is to erase all data in the app and start again. You can restore a backup afterwards.', yes: 'Erase')) {
                    await widget.onForgot();
                  }
                },
                child: Text('Forgot PIN? Erase the app and start over', style: TextStyle(color: t.mut)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

Future<void> pinSheet(BuildContext context, AppLockState ls) async {
  final cur = TextEditingController(), nw = TextEditingController(), rp = TextEditingController();
  await formSheet(context, title: ls.enabled ? 'Change PIN' : 'Set a PIN', fields: (ctx, _) => [
    if (ls.enabled) ...[Field(label: 'Current PIN', controller: cur, keyboard: TextInputType.number, obscure: true), gap12],
    Field(label: 'New PIN (4 to 6 digits)', controller: nw, keyboard: TextInputType.number, obscure: true),
    gap12,
    Field(label: 'Repeat new PIN', controller: rp, keyboard: TextInputType.number, obscure: true),
  ], onSave: (ctx) async {
    if (ls.enabled && !ls.check(cur.text.trim())) {
      snack(ctx, 'The current PIN is wrong.');
      return false;
    }
    final n = nw.text.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(n)) {
      snack(ctx, 'A PIN must be 4 to 6 digits.');
      return false;
    }
    if (n != rp.text.trim()) {
      snack(ctx, 'The two PINs do not match.');
      return false;
    }
    await ls.setPin(n);
    return true;
  });
  cur.dispose();
  nw.dispose();
  rp.dispose();
}

class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key, required this.ls});
  final AppLockState ls;
  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  bool bioOk = false;

  @override
  void initState() {
    super.initState();
    Plat.bioAvailable().then((v) {
      if (mounted) setState(() => bioOk = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ls = widget.ls;
    return AnimatedBuilder(
      animation: ls,
      builder: (context, _) {
        final t = Tk.of(context);
        const delays = [MapEntry('0', 'Immediately'), MapEntry('1', '1 minute'), MapEntry('5', '5 minutes'), MapEntry('15', '15 minutes'), MapEntry('60', '1 hour')];
        return ListView(padding: const EdgeInsets.all(16), children: [
          PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(ls.enabled ? 'PIN lock is on' : 'App lock is off', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink)),
            const SizedBox(height: 4),
            Text(ls.enabled ? 'The app asks for your PIN when you open it and after it has been in the background.' : 'Anyone who opens the app on this phone can see your money records.', style: TextStyle(fontSize: 13, color: t.mut)),
            gap12,
            FilledButton(onPressed: () => pinSheet(context, ls), child: Text(ls.enabled ? 'Change PIN' : 'Set a PIN')),
            if (ls.enabled) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  if (await confirmDialog(context, 'Remove the lock?', 'Anyone who opens the app will be able to see your records.', yes: 'Remove')) await ls.removePin();
                },
                style: OutlinedButton.styleFrom(foregroundColor: t.exp),
                child: const Text('Remove the lock'),
              ),
            ],
          ])),
          if (ls.enabled) ...[
            PCard(child: SelectField(label: 'Lock again after the app has been left for', value: delays.firstWhere((d) => d.key == '${ls.delay}', orElse: () => delays[1]).value, onTap: () async {
              final r = await pickOne(context, 'Auto-lock', delays, current: '${ls.delay}');
              if (r != null) await ls.setDelay(int.parse(r));
            })),
            PCard(child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Fingerprint or face unlock', style: TextStyle(fontWeight: FontWeight.w600, color: t.ink)),
                Text(bioOk ? 'Use the phone\u2019s own unlock instead of typing the PIN.' : 'Not available: set up a fingerprint or face on this phone first.', style: TextStyle(fontSize: 12.5, color: t.mut)),
              ])),
              Switch(value: ls.bio && bioOk, onChanged: bioOk ? (v) => ls.setBio(v) : null),
            ])),
          ],
          Text('The lock hides the app but does not encrypt the data stored on the phone. Keep a backup: if you forget the PIN, the only way in is to erase the app.', style: TextStyle(fontSize: 12.5, color: t.mut)),
        ]);
      },
    );
  }
}
