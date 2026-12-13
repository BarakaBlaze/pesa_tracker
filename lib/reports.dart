// Pure Dart: every number on the Reports screens (same rules as the web app).
import 'model.dart';
import 'store.dart';
import 'domain.dart';

int elapsedDays(Range r, DateTime now) {
  final today = ymd(now);
  final e = r.to.compareTo(today) > 0 ? today : r.to;
  final d = daysBetween(r.from, e) + 1;
  return d < 1 ? 1 : d;
}

class Bucket {
  final String label, from, to;
  double inc = 0, exp = 0;
  Bucket(this.label, this.from, this.to);
}

List<Bucket> buckets(Range r, String per, DateTime now, Iterable<Tx> ts) {
  final o = <Bucket>[];
  if (per == 'day') return o;
  if (per == 'week' || per == 'month') {
    for (var d = DateTime.parse(r.from); ymd(d).compareTo(r.to) <= 0; d = DateTime(d.year, d.month, d.day + 1)) {
      final k = ymd(d);
      o.add(Bucket('${d.day}', k, k));
    }
  } else {
    var s = DateTime.parse(r.from);
    s = DateTime(s.year, s.month, 1);
    if (per == 'all') {
      final c = DateTime(now.year, now.month - 23, 1);
      if (s.isBefore(c)) s = c;
    }
    final end = DateTime.parse(r.to);
    while (!s.isAfter(end)) {
      o.add(Bucket(mon3(s.month), ymd(s), ymd(DateTime(s.year, s.month + 1, 0))));
      s = DateTime(s.year, s.month + 1, 1);
    }
  }
  for (final b in o) {
    for (final t in ts) {
      if (t.date.compareTo(b.from) >= 0 && t.date.compareTo(b.to) <= 0) {
        if (t.type == 'income') b.inc += t.amt;
        if (t.type == 'expense') b.exp += t.amt;
      }
    }
  }
  return o;
}

List<MapEntry<String, double>> _sortDesc(Map<String, double> m) {
  final e = m.entries.toList().asMap().entries.toList()
    ..sort((a, b) {
      final c = b.value.value.compareTo(a.value.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return e.map((x) => x.value).toList();
}

List<MapEntry<String, double>> catTotals(Iterable<Tx> ts) {
  final m = <String, double>{};
  for (final t in ts) {
    if (t.type == 'expense') m[t.cat] = (m[t.cat] ?? 0) + t.amt;
  }
  return _sortDesc(m);
}

/// Donut slices: top 7 + "Others" when there are more than 8 categories.
List<MapEntry<String, double>> donutRows(Iterable<Tx> ts) {
  final rows = catTotals(ts);
  if (rows.length <= 8) return rows;
  final rest = rows.skip(7).fold(0.0, (s, e) => s + e.value);
  return [...rows.take(7), MapEntry('Others', rest)];
}

// ---------- cash flow ----------
class AccFlow {
  final String name;
  final double inn, out;
  AccFlow(this.name, this.inn, this.out);
  double get net => inn - out;
}

class CashFlow {
  final double op, inc, exp;
  final List<AccFlow> accs;
  final List<Bucket> buckets;
  CashFlow(this.op, this.inc, this.exp, this.accs, this.buckets);
  double get close => op + inc - exp;
  String get rate => inc > 0 ? '${jsRound((inc - exp) / inc * 100)}%' : '\u2013';
}

CashFlow flow(Store s, Range r, String per, DateTime now) {
  final ts = s.txIn(r);
  final op = s.accounts.fold(0.0, (x, a) => x + a.open) + s.net(s.tx.where((t) => t.date.compareTo(r.from) < 0));
  final accs = <AccFlow>[];
  for (final a in s.accounts) {
    var i = 0.0, o = 0.0;
    for (final t in ts) {
      if (t.acc != a.id && t.to != a.id) continue;
      if ((t.type == 'income' && t.acc == a.id) || (t.type == 'transfer' && t.to == a.id)) i += t.amt;
      if (t.acc == a.id && t.type != 'income') o += t.amt;
    }
    accs.add(AccFlow(a.name, i, o));
  }
  return CashFlow(op, s.inc(ts), s.exs(ts), accs, buckets(r, per, now, ts));
}

// ---------- spending analysis ----------
class Spend {
  final double total, prev, dailyAvg;
  final int count;
  final String change;
  final List<MapEntry<String, double>> cats;
  final Map<String, List<MapEntry<String, double>>> subs;
  final List<Tx> top;
  Spend(this.total, this.prev, this.dailyAvg, this.count, this.change, this.cats, this.subs, this.top);
}

Spend spending(Store s, String per, int off, DateTime now) {
  final r = rng(per, off, now, firstDate: s.firstDate), pr = rng(per, off - 1, now, firstDate: s.firstDate);
  final ts = s.txIn(r), ex = ts.where((t) => t.type == 'expense').toList();
  final tot = s.exs(ts), pt = s.exs(s.txIn(pr));
  final subs = <String, Map<String, double>>{};
  for (final t in ex) {
    if (t.sub.isNotEmpty) {
      final m = subs.putIfAbsent(t.cat, () => {});
      m[t.sub] = (m[t.sub] ?? 0) + t.amt;
    }
  }
  final top = ex.asMap().entries.toList()
    ..sort((a, b) {
      final c = b.value.amt.compareTo(a.value.amt);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  final change = (per == 'all' || pt == 0) ? '' : '${tot >= pt ? '+' : '\u2212'}${jsRound((tot - pt) / pt * 100).abs()}% vs ${pr.label}';
  return Spend(tot, pt, tot / elapsedDays(r, now), ex.length, change, catTotals(ts), {for (final e in subs.entries) e.key: _sortDesc(e.value)}, top.take(5).map((e) => e.value).toList());
}

// ---------- budget report ----------
class BudgetRow {
  final String cat;
  final double limit, spent;
  BudgetRow(this.cat, this.limit, this.spent);
  double get pct => limit > 0 ? spent / limit * 100 : 0;
}

class BudgetRep {
  final List<BudgetRow> rows;
  final List<MapEntry<String, double>> unbudgeted;
  final double limit, spent;
  final int over;
  BudgetRep(this.rows, this.unbudgeted, this.limit, this.spent, this.over);
}

BudgetRep budgetReport(Store s, Range r, String per, DateTime now) {
  final f = {'day': 1 / 30.4, 'week': 7 / 30.4, 'month': 1.0, 'quarter': 3.0, 'year': 12.0}[per] ?? elapsedDays(r, now) / 30.4;
  final sp = s.spentByCat(r);
  final rows = [for (final c in s.budgets.keys) BudgetRow(c, s.limitOf(c) * f, sp[c] ?? 0)];
  final un = [for (final e in sp.entries) if (!s.budgets.containsKey(e.key)) e];
  return BudgetRep(rows, un, rows.fold(0.0, (x, b) => x + b.limit), rows.fold(0.0, (x, b) => x + b.spent), rows.where((b) => b.spent > b.limit).length);
}

// ---------- goals ----------
String goalNote(Goal g, DateTime now, String cur) {
  final rem = (g.target - g.saved) < 0 ? 0.0 : g.target - g.saved;
  if (rem == 0) return 'Goal reached';
  if (g.date.isEmpty) return 'No target date';
  final n = daysLeft(g.date, now);
  if (n < 0) return 'Target date passed';
  final months = (n / 30.4) < 1 ? 1.0 : n / 30.4;
  return '$n days left \u00b7 save ${fmtMoney(rem / months, cur)} a month to get there';
}

// ---------- debts ----------
class DebtRep {
  final double owed, owe, overdueAmt, settledAmt;
  final int overdue, settled;
  final List<Debt> open;
  DebtRep(this.owed, this.owe, this.overdue, this.overdueAmt, this.settled, this.settledAmt, this.open);
  double get net => owed - owe;
}

DebtRep debtReport(Store s, DateTime now) {
  final op = s.debts.where((d) => !d.done).toList();
  double sum(Iterable<Debt> l) => l.fold(0.0, (x, d) => x + d.total);
  final od = op.where((d) => d.due.isNotEmpty && daysLeft(d.due, now) < 0).toList();
  final done = s.debts.where((d) => d.done).toList();
  final sorted = op.asMap().entries.toList()
    ..sort((a, b) {
      final c = (a.value.due.isEmpty ? '9' : a.value.due).compareTo(b.value.due.isEmpty ? '9' : b.value.due);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return DebtRep(sum(op.where((d) => d.dir == 'owed')), sum(op.where((d) => d.dir == 'owe')), od.length, sum(od), done.length, sum(done), sorted.map((e) => e.value).toList());
}

// ---------- net worth ----------
class NetWorth {
  final double cash, receivable, payable;
  final List<MapEntry<String, double>> monthEnd;
  NetWorth(this.cash, this.receivable, this.payable, this.monthEnd);
  double get total => cash + receivable - payable;
}

NetWorth netWorth(Store s, DateTime now) {
  final op = s.debts.where((d) => !d.done);
  final o0 = s.accounts.fold(0.0, (x, a) => x + a.open);
  final me = <MapEntry<String, double>>[];
  for (var i = 5; i >= 0; i--) {
    final e = DateTime(now.year, now.month - i + 1, 0);
    me.add(MapEntry('${mon3(e.month)} ${e.year.toString().substring(2)}', o0 + s.net(s.tx.where((t) => t.date.compareTo(ymd(e)) <= 0))));
  }
  return NetWorth(s.accounts.fold(0.0, (x, a) => x + s.accBal(a.id)), op.where((d) => d.dir == 'owed').fold(0.0, (x, d) => x + d.total), op.where((d) => d.dir == 'owe').fold(0.0, (x, d) => x + d.total), me);
}
