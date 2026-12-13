// Pure Dart: budgets, goals, debts, planned payments, shopping lists, reminders, notification schedule.
import 'model.dart';
import 'store.dart';

class Goal extends Rec {
  Goal(super.j);
  factory Goal.create({required String name, required double target, double saved = 0, String date = ''}) =>
      Goal({'id': uid(), 'name': name, 'target': target, 'saved': saved, 'date': date});
  String get name => toStr(j['name']);
  set name(String v) => j['name'] = v;
  double get target => toNum(j['target']);
  set target(double v) => j['target'] = v;
  double get saved => toNum(j['saved']);
  set saved(double v) => j['saved'] = v;
  String get date => toStr(j['date']);
  set date(String v) => j['date'] = v;
}

class Debt extends Rec {
  Debt(super.j);
  factory Debt.create({required String dir, required String who, required double amt, String due = '', String note = ''}) =>
      Debt({'id': uid(), 'dir': dir, 'who': who, 'amt': amt, 'due': due, 'note': note, 'done': false});
  String get dir => toStr(j['dir']); // 'owed' = someone owes me, 'owe' = I owe someone
  set dir(String v) => j['dir'] = v;
  String get who => toStr(j['who']);
  set who(String v) => j['who'] = v;
  double get amt => toNum(j['amt']);
  set amt(double v) => j['amt'] = v;
  String get due => toStr(j['due']);
  set due(String v) => j['due'] = v;
  String get note => toStr(j['note']);
  set note(String v) => j['note'] = v;
  bool get done => j['done'] == true;
  set done(bool v) => j['done'] = v;
  /// Agreed return in percent of the amount (a flat percentage, for example 10 means 10% extra). 0 = none.
  double get rate => toNum(j['rate']) < 0 ? 0 : toNum(j['rate']);
  set rate(double v) {
    if (v > 0) {
      j['rate'] = v;
    } else {
      j.remove('rate');
    }
  }

  /// What is really expected back: the amount plus its return.
  double get total => rate > 0 ? roundMoney(amt * (1 + rate / 100)) : amt;
  /// The extra money earned (or owed) because of the rate.
  double get extra => total - amt;
}

double roundMoney(double v) => (v * 100).roundToDouble() / 100;

class Plan extends Rec {
  Plan(super.j);
  factory Plan.create({required String name, required double amt, required String acc, required String cat, String sub = '', required String date, String freq = 'monthly', int every = 30, int remind = 3}) =>
      Plan({'id': uid(), 'name': name, 'amt': amt, 'acc': acc, 'cat': cat, 'sub': sub, 'date': date, 'freq': freq, 'every': every, 'remind': remind, 'active': true});
  String get name => toStr(j['name']);
  set name(String v) => j['name'] = v;
  double get amt => toNum(j['amt']);
  set amt(double v) => j['amt'] = v;
  String get acc => toStr(j['acc']);
  set acc(String v) => j['acc'] = v;
  String get cat => toStr(j['cat']);
  set cat(String v) => j['cat'] = v;
  String get sub => toStr(j['sub']);
  set sub(String v) => j['sub'] = v;
  String get date => toStr(j['date']);
  set date(String v) => j['date'] = v;
  String get freq => toStr(j['freq']).isEmpty ? 'monthly' : toStr(j['freq']);
  set freq(String v) => j['freq'] = v;
  int get every => j['every'] == null ? 30 : toNum(j['every']).round();
  set every(int v) => j['every'] = v;
  int get remind => j['remind'] == null ? 3 : toNum(j['remind']).round();
  set remind(int v) => j['remind'] = v;
  bool get active => j['active'] != false;
  set active(bool v) => j['active'] = v;
}

class ShopItem extends Rec {
  ShopItem(super.j);
  factory ShopItem.create(String name, double price) => ShopItem({'id': uid(), 'name': name, 'price': price, 'done': false});
  String get name => toStr(j['name']);
  set name(String v) => j['name'] = v;
  double get price => toNum(j['price']);
  set price(double v) => j['price'] = v;
  bool get done => j['done'] == true;
  double get paid => toNum(j['paid']);
  String get txId => toStr(j['tx']);
}

class ShopList extends Rec {
  ShopList(super.j);
  factory ShopList.create(String name) => ShopList({'id': uid(), 'name': name, 'items': <dynamic>[]});
  String get name => toStr(j['name']);
  set name(String v) => j['name'] = v;
  List<ShopItem> get items => (j['items'] is List ? j['items'] as List : const []).whereType<Map>().map((e) => ShopItem(e as Map<String, dynamic>)).toList();
  void add(ShopItem i) {
    if (j['items'] is! List) j['items'] = <dynamic>[];
    (j['items'] as List).add(i.j);
  }
  void remove(String id) => (j['items'] as List?)?.removeWhere((e) => e is Map && e['id'] == id);
  double get toBuy => items.where((i) => !i.done).fold(0.0, (s, i) => s + i.price);
}

const Map<String, String> freqLabels = {
  'once': 'One time', 'weekly': 'Weekly', 'biweekly': 'Every 2 weeks', 'monthly': 'Monthly',
  'quarterly': 'Every 3 months', 'yearly': 'Yearly', 'days': 'Every N days',
};

DateTime addMonths(DateTime d, int m) {
  final t = DateTime(d.year, d.month + m, 1);
  final last = DateTime(t.year, t.month + 1, 0).day;
  return DateTime(t.year, t.month, d.day > last ? last : d.day);
}

String nextDate(String s, String f, int n) {
  final d = DateTime.parse(s);
  switch (f) {
    case 'weekly': return ymd(DateTime(d.year, d.month, d.day + 7));
    case 'biweekly': return ymd(DateTime(d.year, d.month, d.day + 14));
    case 'days': return ymd(DateTime(d.year, d.month, d.day + (n < 1 ? 1 : n)));
    case 'monthly': return ymd(addMonths(d, 1));
    case 'quarterly': return ymd(addMonths(d, 3));
    case 'yearly': return ymd(addMonths(d, 12));
    default: return s;
  }
}

/// Whole days from today to [date] (negative = overdue).
int daysLeft(String date, DateTime now) {
  final a = DateTime.parse(date), b = DateTime(now.year, now.month, now.day);
  return DateTime.utc(a.year, a.month, a.day).difference(DateTime.utc(b.year, b.month, b.day)).inDays;
}

class NotifCfg {
  final bool collect, pay, plan, budget;
  final int lead, pct;
  NotifCfg(Map<String, dynamic> m)
      : collect = m['collect'] != false,
        pay = m['pay'] != false,
        plan = m['plan'] != false,
        budget = m['budget'] != false,
        lead = m['lead'] == null ? 3 : toNum(m['lead']).round(),
        pct = (m['pct'] == null || toNum(m['pct']) == 0) ? 80 : toNum(m['pct']).round();
}

class Reminder {
  final String kind; // collect | pay | plan | budget
  final int n;
  final Debt? d;
  final Plan? p;
  final String cat;
  final double pct;
  Reminder(this.kind, this.n, {this.d, this.p, this.cat = '', this.pct = 0});
}

class ScheduledNote {
  final int id;
  final String title, body;
  final DateTime at;
  ScheduledNote(this.id, this.title, this.body, this.at);
  Map<String, dynamic> toMap() => {'id': id, 'title': title, 'body': body, 'at': at.millisecondsSinceEpoch};
}

extension StoreX on Store {
  NotifCfg get notifCfg => NotifCfg(notif);

  Future<void> _put<T extends Rec>(List<T> l, T r) {
    final i = l.indexWhere((x) => x.id == r.id);
    if (i >= 0) { l[i] = r; } else { l.add(r); }
    return commit();
  }

  // ----- budgets -----
  double limitOf(String cat) => toNum(budgets[cat]);
  Future<void> setBudget(String cat, double v) {
    if (v <= 0) { budgets.remove(cat); } else { budgets[cat] = v; }
    return commit();
  }
  Map<String, double> spentByCat(Range r) {
    final m = <String, double>{};
    for (final t in txIn(r)) {
      if (t.type == 'expense') m[t.cat] = (m[t.cat] ?? 0) + t.amt;
    }
    return m;
  }

  // ----- goals -----
  Future<void> saveGoal(Goal g) => _put(goals, g);
  Future<void> deleteGoal(String id) { goals.removeWhere((g) => g.id == id); return commit(); }
  Future<void> addToGoal(Goal g, double a) { g.saved = g.saved + a; return commit(); }

  // ----- debts -----
  Future<void> saveDebt(Debt d) => _put(debts, d);
  Future<void> deleteDebt(String id) { debts.removeWhere((d) => d.id == id); return commit(); }
  /// Money received (they owe me) or paid (I owe): records it in an account and reduces or closes the debt.
  Future<void> settleDebt(Debt d, double a, String acc, DateTime now) {
    final own = d.dir == 'owed';
    tx.add(Tx.create()
      ..type = own ? 'income' : 'expense'
      ..amt = a
      ..cat = 'Other'
      ..date = ymd(now)
      ..note = '${own ? 'Repaid by ' : 'Paid to '}${d.who}'
      ..acc = acc);
    final left = d.total - a; // what is still expected after this payment
    if (left <= 0.005) {
      d.done = true;
    } else {
      d.amt = roundMoney(left / (1 + d.rate / 100));
    }
    return commit();
  }

  // ----- planned payments -----
  Future<void> savePlan(Plan p) => _put(plans, p);
  Future<void> deletePlan(String id) { plans.removeWhere((p) => p.id == id); return commit(); }
  Future<void> advancePlan(Plan p, DateTime now) {
    if (p.freq == 'once') {
      p.active = false;
    } else {
      var k = 0;
      do {
        p.date = nextDate(p.date, p.freq, p.every);
        k++;
      } while (p.date.compareTo(ymd(now)) < 0 && k < 500);
    }
    return commit();
  }
  Future<void> payPlan(Plan p, {required double amt, required String acc, required String cat, required String sub, required String date, required DateTime now}) {
    tx.add(Tx.create()
      ..type = 'expense'
      ..amt = amt
      ..cat = cat
      ..sub = sub
      ..date = date
      ..acc = acc
      ..note = p.name);
    return advancePlan(p, now);
  }

  // ----- shopping -----
  Future<void> saveList(ShopList l) => _put(lists, l);
  Future<void> deleteList(String id) { lists.removeWhere((l) => l.id == id); return commit(); }
  Future<void> addItem(ShopList l, String name, double price) { l.add(ShopItem.create(name, price)); return commit(); }
  Future<void> deleteItem(ShopList l, String id) { l.remove(id); return commit(); }
  Future<void> buyItem(ShopItem i, {required double paid, required String acc, required String cat, required String sub, required String date}) {
    final t = Tx.create()
      ..type = 'expense'
      ..amt = paid
      ..cat = cat
      ..sub = sub
      ..date = date
      ..acc = acc
      ..note = i.name;
    tx.add(t);
    i.j['done'] = true;
    i.j['paid'] = paid;
    i.j['tx'] = t.id;
    return commit();
  }
  Future<void> unbuyItem(ShopItem i) {
    tx.removeWhere((t) => t.id == i.txId);
    i.j['done'] = false;
    i.j.remove('paid');
    i.j.remove('tx');
    return commit();
  }

  // ----- reminders (same rules as the web app) -----
  List<Reminder> reminders(DateTime now) {
    final c = notifCfg;
    final o = <Reminder>[];
    for (final d in debts) {
      if (d.done || d.due.isEmpty) continue;
      final k = d.dir == 'owed' ? 'collect' : 'pay', n = daysLeft(d.due, now);
      if ((k == 'collect' ? c.collect : c.pay) && n <= c.lead) o.add(Reminder(k, n, d: d));
    }
    for (final p in plans) {
      if (!p.active) continue;
      final n = daysLeft(p.date, now);
      if (c.plan && n <= p.remind) o.add(Reminder('plan', n, p: p));
    }
    if (c.budget) {
      final sp = spentByCat(rng('month', 0, now));
      budgets.forEach((cat, l) {
        final lim = toNum(l);
        if (lim <= 0) return;
        final pc = (sp[cat] ?? 0) / lim * 100;
        if (pc >= c.pct) o.add(Reminder('budget', 99, cat: cat, pct: pc));
      });
    }
    final idx = o.asMap().entries.toList()..sort((a, b) => a.value.n != b.value.n ? a.value.n.compareTo(b.value.n) : a.key.compareTo(b.key));
    return idx.map((e) => e.value).toList();
  }

  /// Phone notifications to schedule: 9:00 on the day (and N days before for debts).
  List<ScheduledNote> notifSchedule(DateTime now) {
    final c = notifCfg;
    final out = <ScheduledNote>[];
    DateTime at(String d, int k) {
      final x = DateTime.parse(d);
      return DateTime(x.year, x.month, x.day - k, 9);
    }
    void add(String title, String body, DateTime when) {
      if (when.isAfter(now) && out.length < 60) out.add(ScheduledNote(out.length + 1, title, body, when));
    }
    for (final d in debts) {
      if (d.done || d.due.isEmpty) continue;
      final collect = d.dir == 'owed';
      if (!(collect ? c.collect : c.pay)) continue;
      final t = collect ? 'Ask ${d.who} to pay back' : 'Pay ${d.who}';
      if (c.lead > 0) add(t, '${fmtMoney(d.total, cur)} is due in ${c.lead} day${c.lead > 1 ? 's' : ''}', at(d.due, c.lead));
      add(t, '${fmtMoney(d.total, cur)} is due today', at(d.due, 0));
    }
    if (c.plan) {
      for (final p in plans) {
        if (!p.active) continue;
        String? d = p.date;
        var i = 0;
        do {
          add('Planned payment: ${p.name}', '${fmtMoney(p.amt, cur)} due on $d', at(d!, p.remind));
          d = p.freq == 'once' ? null : nextDate(d, p.freq, p.every);
        } while (d != null && ++i < 6);
      }
    }
    return out;
  }

  /// Things due in the next 30 days that are not yet in "needs attention".
  List<Reminder> upcoming(DateTime now) {
    final c = notifCfg;
    final o = <Reminder>[];
    for (final d in debts) {
      if (d.done || d.due.isEmpty) continue;
      final n = daysLeft(d.due, now);
      if (n > c.lead && n <= 30) o.add(Reminder(d.dir == 'owed' ? 'collect' : 'pay', n, d: d));
    }
    for (final p in plans) {
      if (!p.active) continue;
      final n = daysLeft(p.date, now);
      if (n > p.remind && n <= 30) o.add(Reminder('plan', n, p: p));
    }
    final idx = o.asMap().entries.toList()..sort((a, b) => a.value.n != b.value.n ? a.value.n.compareTo(b.value.n) : a.key.compareTo(b.key));
    return idx.map((e) => e.value).toList();
  }
}
