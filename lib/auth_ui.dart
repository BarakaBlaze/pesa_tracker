// Login and register (username + password, stored only on this phone) and the gate that holds the app until then.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'accounts.dart';
import 'cloud.dart';
import 'google_auth.dart';
import 'kit.dart';
import 'kit2.dart';
import 'store.dart';

class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.accounts, required this.store, required this.persist, required this.prefs, required this.child});
  final Accounts accounts;
  final Store store;
  final KeyedPersist persist;
  final SharedPreferences prefs;
  final Widget child;
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool ready = false;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    widget.accounts.addListener(_changed);
    final u = widget.accounts.current;
    if (u != null) {
      loading = true;
      _open(u).then((_) {
        if (mounted) {
          setState(() {
            ready = true;
            loading = false;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    widget.accounts.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (widget.accounts.current == null && ready && mounted) {
      widget.persist.key = null;
      widget.store.unload();
      setState(() => ready = false);
    }
  }

  Future<void> _open(LocalUser u) async {
    widget.persist.key = widget.accounts.stateKeyFor(u.id);
    await widget.store.load();
  }

  @override
  Widget build(BuildContext context) {
    if (ready) return widget.child;
    if (loading) return Scaffold(backgroundColor: Tk.of(context).bg, body: const Center(child: CircularProgressIndicator()));
    return AuthScreen(accounts: widget.accounts, store: widget.store, prefs: widget.prefs, open: _open, enter: () => setState(() => ready = true));
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.accounts, required this.store, required this.prefs, required this.open, required this.enter});
  final Accounts accounts;
  final Store store;
  final SharedPreferences prefs;
  final Future<void> Function(LocalUser) open;
  final VoidCallback enter;
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool register = false;
  bool busy = false;
  bool show = false;
  String? error;
  final nameC = TextEditingController();
  final passC = TextEditingController();
  final pass2C = TextEditingController();

  @override
  void initState() {
    super.initState();
    // First time on this phone: start on "Create account".
    register = widget.accounts.users.isEmpty;
  }

  @override
  void dispose() {
    nameC.dispose();
    passC.dispose();
    pass2C.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (busy) return;
    final name = nameC.text, pass = passC.text;
    if (register && pass != pass2C.text) {
      setState(() => error = 'The two passwords are not the same.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await Future<void>.delayed(const Duration(milliseconds: 30)); // lets the button show its busy state first
      final u = register ? await widget.accounts.register(name, pass) : await widget.accounts.login(name, pass);
      await widget.open(u);
      if (register && widget.store.tx.isEmpty && mounted) await _offerRestore();
      if (mounted) widget.enter();
    } on AuthError catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Something went wrong. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// A new account on a new phone: offer to bring a backup back from Google Drive.
  Future<void> _offerRestore() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Restore a backup?'),
        content: const Text('If you saved a backup to Google Drive before, Pesa can bring your data back now. You can also do this later from the profile icon.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Use Google Drive')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    try {
      final p = await GoogleAuth.instance.signIn();
      if (p == null || !mounted) return;
      await runRestore(context, BackupController(widget.store, widget.prefs));
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  Future<void> _forgot() async {
    final t = Tk.of(context);
    final u = widget.accounts.users.where((x) => x.name.toLowerCase() == nameC.text.trim().toLowerCase()).toList();
    final del = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Forgot your password?'),
        content: Text(
          'Passwords are kept only on this phone, so they cannot be reset.\n\n'
          'If you made a Google Drive backup, you can delete this account, create it again, and restore the backup.'
          '${u.isEmpty ? '\n\nType your username first to delete that account.' : ''}',
          style: TextStyle(color: t.ink, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Close')),
          if (u.isNotEmpty) FilledButton(style: FilledButton.styleFrom(backgroundColor: t.exp), onPressed: () => Navigator.pop(c, true), child: Text('Delete ${u.first.name}')),
        ],
      ),
    );
    if (del != true || !mounted) return;
    final sure = await confirmDialog(context, 'Delete this account?', 'All of "${u.first.name}" data on this phone will be erased. This cannot be undone.');
    if (!sure || !mounted) return;
    await widget.accounts.deleteAccount(u.first.id);
    if (mounted) {
      setState(() {
        passC.clear();
        register = widget.accounts.users.isEmpty;
        error = null;
      });
      snack(context, 'Account deleted. You can create it again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    Widget eye() => IconButton(onPressed: () => setState(() => show = !show), icon: Icon(show ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: t.mut, size: 20));
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Center(child: Image.asset('assets/icon.png', width: 84, height: 84)),
                  const SizedBox(height: 12),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('P', style: TextStyle(fontSize: 38, fontWeight: FontWeight.w700, color: brand)),
                    Text('esa', style: TextStyle(fontSize: 38, fontWeight: FontWeight.w700, color: t.ink)),
                  ]),
                  const SizedBox(height: 4),
                  Text(register ? 'Create your account' : 'Welcome back', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: t.mut)),
                  const SizedBox(height: 22),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [ButtonSegment(value: false, label: Text('Log in')), ButtonSegment(value: true, label: Text('Register'))],
                    selected: {register},
                    onSelectionChanged: busy
                        ? null
                        : (v) => setState(() {
                              register = v.first;
                              error = null;
                            }),
                  ),
                  const SizedBox(height: 18),
                  Field(label: 'Username', controller: nameC, autofillHints: const [AutofillHints.username], hint: register ? 'for example baraka' : null),
                  gap12,
                  Field(label: 'Password', controller: passC, obscure: !show, suffix: eye(), autofillHints: [register ? AutofillHints.newPassword : AutofillHints.password], onSubmit: register ? null : (_) => _submit(), hint: register ? 'at least 6 characters' : null),
                  if (register) ...[
                    gap12,
                    Field(label: 'Repeat password', controller: pass2C, obscure: !show, onSubmit: (_) => _submit()),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Icons.error_outline, size: 18, color: t.exp),
                      const SizedBox(width: 8),
                      Expanded(child: Text(error!, style: TextStyle(fontSize: 13, color: t.exp))),
                    ]),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: busy ? null : _submit,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                    child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(register ? 'Create account' : 'Log in'),
                  ),
                  if (!register) TextButton(onPressed: busy ? null : _forgot, child: const Text('Forgot password?')),
                  const SizedBox(height: 8),
                  Text('Your account and data stay on this phone. Google Drive is only used if you choose to back up.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.4, color: t.mut)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Change password" for the logged-in account.
Future<void> changePasswordDialog(BuildContext context, Accounts accounts) async {
  final u = accounts.current;
  if (u == null) return;
  final oldC = TextEditingController(), newC = TextEditingController(), repC = TextEditingController();
  String? err;
  var busy = false;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setS) => AlertDialog(
        title: const Text('Change password'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Field(label: 'Current password', controller: oldC, obscure: true),
            const SizedBox(height: 12),
            Field(label: 'New password (at least 6 characters)', controller: newC, obscure: true),
            const SizedBox(height: 12),
            Field(label: 'Repeat new password', controller: repC, obscure: true),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: TextStyle(fontSize: 13, color: Tk.of(c).exp))),
          ]),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    if (newC.text != repC.text) {
                      setS(() => err = 'The two new passwords are not the same.');
                      return;
                    }
                    setS(() {
                      busy = true;
                      err = null;
                    });
                    try {
                      await accounts.changePassword(u.id, oldC.text, newC.text);
                      if (c.mounted) Navigator.pop(c);
                      if (context.mounted) snack(context, 'Password changed.');
                    } on AuthError catch (e) {
                      setS(() {
                        err = e.message;
                        busy = false;
                      });
                    }
                  },
            child: const Text('Change'),
          ),
        ],
      ),
    ),
  );
  oldC.dispose();
  newC.dispose();
  repC.dispose();
}
