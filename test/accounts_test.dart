import 'dart:convert';
import '../lib/accounts.dart';
import '../lib/model.dart';
import '../lib/store.dart';

int pass = 0, fail = 0;
void ok(bool c, String n) {
  if (c) {
    pass++;
  } else {
    fail++;
    print('FAIL $n');
  }
}

Future<String?> err(Future<void> Function() f) async {
  try {
    await f();
    return null;
  } on AuthError catch (e) {
    return e.message;
  }
}

Future<void> main() async {
  final kv = MemoryKV();
  var clock = DateTime(2026, 12, 13, 10);
  final a = Accounts(kv, now: () => clock)..load();
  ok(a.users.isEmpty && a.current == null, 'starts empty');

  // data from before accounts existed
  await kv.set('pesa_state', jsonEncode({'cur': 'TSh', 'tx': [{'id': 't1', 'amount': 5000, 'type': 'expense', 'cat': 'Food and drinks', 'date': '2026-12-01', 'acc': ''}]}));

  ok(await err(() async => a.register('ab', 'secret1')) != null, 'short username refused');
  ok(await err(() async => a.register('bad name', 'secret1')) != null, 'spaces in username refused');
  ok(await err(() async => a.register('baraka', '123')) != null, 'short password refused');
  final t0 = DateTime.now();
  final u1 = await a.register('Baraka', 'secret1');
  print('register took ${DateTime.now().difference(t0).inMilliseconds} ms (includes password hashing)');
  ok(a.current?.id == u1.id, 'registering logs in');
  ok(kv.get('pesa_state') == null && kv.get(a.stateKeyFor(u1.id)) != null, 'earlier data moved to the first account');
  ok(!kv.m.values.any((v) => v.contains('secret1')), 'the password is never stored');
  ok(u1.hash.length == 64 && u1.salt.length == 32, 'hash and salt saved');
  ok(await err(() async => a.register('baraka', 'another1')) == 'That username is already taken.', 'duplicate (any letter case) refused');

  // the first account sees the old data, the second does not
  final p = KeyedPersist(kv);
  final s = Store(p)..p.toString();
  p.key = a.stateKeyFor(u1.id);
  await s.load();
  ok(s.tx.length == 1, 'first account has the old record');
  await s.addTx(Tx({'id': 't2', 'amount': 100, 'type': 'income', 'cat': 'Salary', 'date': '2026-12-02', 'acc': ''}));
  await a.logout();
  ok(a.current == null, 'logout');
  final u2 = await a.register('juma', 'password2');
  p.key = a.stateKeyFor(u2.id);
  await s.load();
  ok(s.tx.isEmpty, 'second account starts empty (no mixing of data)');
  await s.addTx(Tx({'id': 'x1', 'amount': 1, 'type': 'income', 'cat': 'Gift', 'date': '2026-12-03', 'acc': ''}));
  p.key = a.stateKeyFor(u1.id);
  await s.load();
  ok(s.tx.length == 2 && s.tx.every((t) => t.id != 'x1'), 'switching back shows only the first account data');
  p.key = null;
  s.unload();
  ok(s.tx.isEmpty, 'unload clears memory without deleting saved data');
  ok(kv.get(a.stateKeyFor(u1.id))!.contains('t2'), 'saved data still there after unload');

  // login
  await a.logout();
  ok(await err(() async => a.login('baraka', 'wrongpass')) == 'Wrong username or password.', 'wrong password');
  ok(await err(() async => a.login('nobody', 'secret1')) == 'Wrong username or password.', 'unknown user gives the same message');
  final back = await a.login('  BARAKA ', 'secret1');
  ok(back.id == u1.id, 'login ignores letter case and spaces around the name');

  // session survives a restart
  final b = Accounts(kv)..load();
  ok(b.current?.id == u1.id, 'session restored after restart');
  await b.logout();
  final c = Accounts(kv)..load();
  ok(c.current == null && c.users.length == 2, 'logged out stays logged out; users kept');

  // too many tries
  for (var i = 0; i < 5; i++) {
    await err(() async => c.login('juma', 'nope$i'));
  }
  final locked = await err(() async => a.login('juma', 'password2'));
  ok(locked == null, 'a different Accounts object has its own counter (sanity)');
  final d = Accounts(kv, now: () => clock)..load();
  for (var i = 0; i < 5; i++) {
    await err(() async => d.login('juma', 'bad$i'));
  }
  final m = await err(() async => d.login('juma', 'password2'));
  ok(m != null && m.contains('Too many'), 'locked after 5 wrong tries, even with the right password');
  clock = clock.add(const Duration(seconds: 31));
  ok(await err(() async => d.login('juma', 'password2')) == null, 'unlocked after 30 seconds');

  // change password / delete
  ok(await err(() async => d.changePassword(u2.id, 'wrong', 'newpass22')) != null, 'change needs the current password');
  await d.changePassword(u2.id, 'password2', 'newpass22');
  await d.logout();
  ok(await err(() async => d.login('juma', 'password2')) != null, 'old password stops working');
  ok(await err(() async => d.login('juma', 'newpass22')) == null, 'new password works');
  await d.deleteAccount(u2.id);
  ok(d.users.length == 1 && kv.get(d.stateKeyFor(u2.id)) == null && d.current == null, 'delete removes the account and its data');

  // a broken saved list does not crash
  await kv.set('pesa_users', 'not json');
  final e = Accounts(kv)..load();
  ok(e.users.isEmpty, 'damaged account list is ignored safely');

  print('$pass passed, $fail failed');
}
