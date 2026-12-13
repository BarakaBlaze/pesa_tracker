import 'dart:convert';
import '../lib/domain.dart';
import '../lib/model.dart';
import '../lib/reports.dart';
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

Future<void> main() async {
  final s = Store(MemoryPersist());
  await s.load();
  await s.saveAccount(Account.create(name: 'Cash', open: 0));
  final acc = s.accounts.first.id;
  final now = DateTime(2026, 12, 13, 8);

  final d = Debt.create(dir: 'owed', who: 'Juma', amt: 1000000, due: '2026-12-20')..rate = 10;
  await s.saveDebt(d);
  ok(d.total == 1100000 && d.extra == 100000, 'total = amount + 10%');
  final plain = Debt.create(dir: 'owed', who: 'Asha', amt: 500000, due: '2026-12-21');
  await s.saveDebt(plain);
  ok(plain.rate == 0 && plain.total == 500000 && !plain.j.containsKey('rate'), 'no rate: nothing changes, no field stored');
  d.rate = -5;
  ok(d.rate == 0 && d.total == 1000000, 'negative rate means none');
  d.rate = 10;

  final r = debtReport(s, now);
  ok(r.owed == 1600000, 'report counts the amount with its return (1,100,000 + 500,000)');
  ok(netWorth(s, now).receivable == 1600000, 'net worth counts it too');

  final notes = s.notifSchedule(now);
  ok(notes.any((n) => n.body.contains('1,100,000')), 'reminder shows the total to collect');

  // partial payment keeps the rate and reduces what is still expected
  await s.settleDebt(d, 330000, acc, now);
  ok(!d.done && (d.total - 770000).abs() < 0.02 && d.rate == 10, 'after 330,000 received, 770,000 is still expected (rate kept)');
  ok((s.tx.last.amt - 330000).abs() < 1e-9 && s.tx.last.type == 'income', 'the received money is recorded as income');
  await s.settleDebt(d, 770000, acc, now);
  ok(d.done, 'paying the rest closes the debt');
  ok(s.accBal(acc) == 1100000, 'account received the full 1,100,000');

  // paying less than the principal+return does not close it; paying the principal only leaves the return
  final e = Debt.create(dir: 'owe', who: 'Bank', amt: 200000)..rate = 5;
  await s.saveDebt(e);
  await s.settleDebt(e, 200000, acc, now);
  ok(!e.done && (e.total - 10000).abs() < 0.02, 'paying only the amount leaves the 5% (10,000) to pay');
  await s.settleDebt(e, 10000, acc, now);
  ok(e.done, 'closes after the rest');

  // saved in the backup and restored
  final back = Store(MemoryPersist());
  await back.load();
  await back.importJson(s.exportJson());
  final d2 = back.debts.firstWhere((x) => x.who == 'Juma');
  ok(d2.done && d2.rate == 10, 'rate survives backup and restore');
  ok(jsonEncode(back.toJson()) == jsonEncode(s.toJson()), 'backup round trip identical');
  print('$pass passed, $fail failed');
}
