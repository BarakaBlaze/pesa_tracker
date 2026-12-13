// Budget, Goals, Debts and Planned payments screens.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'kit.dart';
import 'sheets.dart';
import 'kit2.dart';
import 'domain.dart';
import 'model.dart';
import 'store.dart';

const double navSpace = 110;
Widget pageList(List<Widget> children) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, navSpace), children: children);

Widget monthNav(BuildContext context, String label, VoidCallback prev, VoidCallback next) {
  final t = Tk.of(context);
  Widget b(IconData i, VoidCallback f) => InkWell(onTap: f, borderRadius: BorderRadius.circular(8), child: Container(width: 30, height: 30, decoration: BoxDecoration(color: t.hov, borderRadius: BorderRadius.circular(8)), child: Icon(i, size: 18, color: t.ink)));
  return Row(mainAxisSize: MainAxisSize.min, children: [
    b(Icons.chevron_left, prev),
    SizedBox(width: 112, child: Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: t.ink))),
    b(Icons.chevron_right, next),
  ]);
}

// ============================ BUDGET ============================
class BudgetPage extends StatefulWidget {
  const BudgetPage({super.key, required this.s});
  final Store s;
  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage> {
  int off = 0;

  Future<void> _limit(String cat) async {
    final s = widget.s;
    final c = TextEditingController(text: s.limitOf(cat) > 0 ? fmtNum(s.limitOf(cat)) : '');
    await formSheet(context, title: 'Monthly limit: $cat', fields: (ctx, setS) => [
      Field(label: 'Limit (${s.cur}), 0 removes it', controller: c, keyboard: const TextInputType.numberWithOptions(decimal: true), big: true),
      const SizedBox(height: 6),
      Text('Limits repeat every month.', style: TextStyle(fontSize: 12.5, color: Tk.of(ctx).mut)),
    ], onSave: (ctx) async {
      final v = parseAmount(c.text);
      if (v == null || v < 0) {
        snack(ctx, 'Enter a number.');
        return false;
      }
      await s.setBudget(cat, v);
      return true;
    });
    c.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return StoreBuilder(
      store: s,
      builder: (context) {
        final t = Tk.of(context);
        final r = rng('month', off, DateTime.now());
        final sp = s.spentByCat(r);
        final lim = s.budgets.keys.fold(0.0, (x, c) => x + s.limitOf(c));
        final spent = s.budgets.keys.fold(0.0, (x, c) => x + (sp[c] ?? 0));
        return pageList([
          PageTitle('Budget', trailing: monthNav(context, r.label, () => setState(() => off--), () => setState(() => off++))),
          PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Budgeted spending used', style: TextStyle(fontSize: 12.5, color: t.mut)),
            const SizedBox(height: 4),
            Text(fmtMoney(spent, s.cur), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: t.ink)),
            Text(lim > 0 ? 'of ${fmtMoney(lim, s.cur)}' : 'No limits set yet. Tap a category to set one.', style: TextStyle(fontSize: 14, color: t.mut)),
            if (lim > 0) ...[gap12, Bar(value: spent / lim, color: barColor(context, spent / lim * 100))],
          ])),
          PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
            for (var k = 0; k < s.expCats.length; k++) ...[
              Builder(builder: (context) {
                final c = s.expCats[k].name, l = s.limitOf(c), v = sp[c] ?? 0;
                return InkWell(
                  onTap: () => _limit(c),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        CatBadge(color: hexColor(s.catColor(c)), icon: iconFor(s.catIcon(c))),
                        const SizedBox(width: 12),
                        Expanded(child: Text(c, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: t.ink))),
                        Text(l > 0 ? '${fmtMoney(v, s.cur)} / ${fmtMoney(l, s.cur)}' : (v > 0 ? '${fmtMoney(v, s.cur)} \u00b7 set a limit' : 'Set a limit'), style: TextStyle(fontSize: 13, color: l > 0 && v > l ? t.exp : t.mut)),
                      ]),
                      if (l > 0) ...[
                        const SizedBox(height: 8),
                        Bar(value: v / l, color: barColor(context, v / l * 100)),
                        if (v > l) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Over by ${fmtMoney(v - l, s.cur)}', style: TextStyle(fontSize: 12.5, color: t.exp))),
                      ],
                    ]),
                  ),
                );
              }),
              if (k < s.expCats.length - 1) Divider(height: 1, color: t.line),
            ],
          ])),
        ]);
      },
    );
  }
}

// ============================ GOALS ============================
class GoalsPage extends StatelessWidget {
  const GoalsPage({super.key, required this.s});
  final Store s;

  Future<void> _edit(BuildContext context, {Goal? g}) async {
    final nameC = TextEditingController(text: g?.name ?? '');
    final tC = TextEditingController(text: g == null ? '' : fmtNum(g.target));
    final sC = TextEditingController(text: g == null ? '0' : fmtNum(g.saved));
    var date = g?.date ?? '';
    await formSheet(context, title: g == null ? 'New goal' : 'Edit goal', fields: (ctx, setS) => [
      Field(label: 'Goal name', controller: nameC, hint: 'Emergency fund, new truck'),
      gap12,
      Field(label: 'Target (${s.cur})', controller: tC, keyboard: const TextInputType.numberWithOptions(decimal: true)),
      gap12,
      Field(label: 'Saved so far', controller: sC, keyboard: const TextInputType.numberWithOptions(decimal: true)),
      gap12,
      SelectField(label: 'Target date', value: longDate(date), onTap: () async {
        final r = await pickDate(ctx, date);
        if (r != null) setS(() => date = r);
      }),
      if (date.isNotEmpty) Align(alignment: Alignment.centerLeft, child: LinkText('Clear date', onTap: () => setS(() => date = ''))),
    ], onSave: (ctx) async {
      final tg = parseAmount(tC.text);
      if (nameC.text.trim().isEmpty || tg == null || tg <= 0) {
        snack(ctx, 'Enter a name and a target amount.');
        return false;
      }
      final x = g ?? Goal.create(name: 'x', target: 1);
      x..name = nameC.text.trim()..target = tg..saved = parseAmount(sC.text) ?? 0..date = date;
      await s.saveGoal(x);
      return true;
    }, onDelete: g == null ? null : () => s.deleteGoal(g.id));
    nameC.dispose(); tC.dispose(); sC.dispose();
  }

  Future<void> _fund(BuildContext context, Goal g) async {
    final c = TextEditingController();
    await formSheet(context, title: 'Add to ${g.name}', fields: (ctx, _) => [Field(label: 'Amount (${s.cur})', controller: c, keyboard: const TextInputType.numberWithOptions(decimal: true), big: true)], onSave: (ctx) async {
      final v = parseAmount(c.text);
      if (v == null || v <= 0) {
        snack(ctx, 'Enter an amount greater than 0.');
        return false;
      }
      await s.addToGoal(g, v);
      return true;
    });
    c.dispose();
  }

  @override
  Widget build(BuildContext context) => StoreBuilder(
        store: s,
        builder: (context) {
          final t = Tk.of(context);
          return pageList([
            PageTitle('Goals', trailing: FilledButton(onPressed: () => _edit(context), child: const Text('New goal'))),
            if (s.goals.isEmpty) PCard(child: const Empty('No goals yet. Add one, like an emergency fund or a new truck.')),
            for (final g in s.goals)
              Builder(builder: (context) {
                final p = g.target > 0 ? g.saved / g.target * 100 : 0.0;
                return PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  InkWell(
                    onTap: () => _edit(context, g: g),
                    child: Row(children: [
                      Expanded(child: Text(g.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink))),
                      if (g.date.isNotEmpty) Text('by ${longDate(g.date)}', style: TextStyle(fontSize: 12.5, color: t.mut)),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  Row(children: [
                    Expanded(child: Text('${fmtMoney(g.saved, s.cur)} of ${fmtMoney(g.target, s.cur)}', style: TextStyle(fontSize: 13.5, color: t.ink))),
                    Text('${jsRound(p > 100 ? 100 : p)}%', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink)),
                  ]),
                  gap8,
                  Bar(value: p / 100),
                  gap12,
                  Align(alignment: Alignment.centerLeft, child: SmallBtn('Add money', onTap: () => _fund(context, g))),
                ]));
              }),
          ]);
        },
      );
}

// ============================ DEBTS ============================
Future<void> debtMessage(BuildContext context, Store s, Debt d) {
  final due = d.due.isEmpty ? 'the agreed date' : d.due;
  final r = d.rate > 0;
  final enAmt = r ? '${fmtMoney(d.amt, s.cur)} I lent you, plus the agreed ${fmtNum(d.rate)}% return (${fmtMoney(d.total, s.cur)} in total)' : '${fmtMoney(d.amt, s.cur)} I lent you';
  final swAmt = r ? '${fmtMoney(d.amt, s.cur)} nilichokukopesha, pamoja na faida ya makubaliano ya ${fmtNum(d.rate)}% (jumla ${fmtMoney(d.total, s.cur)})' : '${fmtMoney(d.amt, s.cur)} nilichokukopesha';
  final en = 'Hello ${d.who}, a friendly reminder about the $enAmt. You promised to return it on $due. Please let me know when you can send it. Thank you.';
  final sw = 'Habari ${d.who}, ni ukumbusho kuhusu kiasi cha $swAmt. Uliahidi kukirudisha tarehe $due. Tafadhali nijulishe utakapokituma. Asante.';
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Message to send'),
      content: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('English', style: TextStyle(fontWeight: FontWeight.w600)),
          SelectableText(en),
          TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: en)); snack(ctx, 'Copied'); }, child: const Text('Copy English')),
          const Text('Kiswahili', style: TextStyle(fontWeight: FontWeight.w600)),
          SelectableText(sw),
          TextButton(onPressed: () { Clipboard.setData(ClipboardData(text: sw)); snack(ctx, 'Copied'); }, child: const Text('Copy Kiswahili')),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
    ),
  );
}

Future<void> settleSheet(BuildContext context, Store s, Debt d) async {
  if (!await needAccount(context, s)) return;
  if (!context.mounted) return;
  final own = d.dir == 'owed';
  var acc = s.accounts.first.id;
  final c = TextEditingController(text: fmtNum(d.total));
  await formSheet(context, title: own ? 'Money received' : 'Payment made', fields: (ctx, setS) => [
    Text(own ? '${d.who} paid you back. This is recorded in your account.' : 'You paid ${d.who}. This is recorded in your account.', style: TextStyle(fontSize: 13, color: Tk.of(ctx).mut)),
    gap12,
    Field(label: 'Amount (${s.cur})', controller: c, keyboard: const TextInputType.numberWithOptions(decimal: true), big: true),
    gap12,
    SelectField(label: own ? 'Received into account' : 'Paid from account', value: s.accName(acc), onTap: () async {
      final r = await pickOne(ctx, 'Account', [for (final x in s.accounts) MapEntry(x.id, x.name)], current: acc);
      if (r != null) setS(() => acc = r);
    }),
  ], onSave: (ctx) async {
    final v = parseAmount(c.text);
    if (v == null || v <= 0) {
      snack(ctx, 'Enter an amount.');
      return false;
    }
    await s.settleDebt(d, v, acc, DateTime.now());
    return true;
  });
  c.dispose();
}

class DebtsPage extends StatefulWidget {
  const DebtsPage({super.key, required this.s});
  final Store s;
  @override
  State<DebtsPage> createState() => _DebtsPageState();
}

class _DebtsPageState extends State<DebtsPage> {
  String tab = 'owed';

  Future<void> _edit({Debt? d}) async {
    final s = widget.s;
    var dir = d?.dir ?? tab;
    final who = TextEditingController(text: d?.who ?? '');
    final amt = TextEditingController(text: d == null ? '' : fmtNum(d.amt));
    final rateC = TextEditingController(text: d == null || d.rate <= 0 ? '' : fmtNum(d.rate));
    final note = TextEditingController(text: d?.note ?? '');
    var due = d?.due ?? '';
    var done = d?.done ?? false;
    await formSheet(context, title: d == null ? 'New debt' : 'Edit debt', fields: (ctx, setS) => [
      Seg(options: const [MapEntry('owed', 'Someone owes me'), MapEntry('owe', 'I owe someone')], value: dir, onChanged: (v) => setS(() => dir = v)),
      gap12,
      Field(label: 'Person', controller: who),
      gap12,
      Field(label: 'Amount (${s.cur})', controller: amt, keyboard: const TextInputType.numberWithOptions(decimal: true)),
      gap12,
      Field(label: 'Return rate, % (optional)', controller: rateC, keyboard: const TextInputType.numberWithOptions(decimal: true), hint: 'Only if extra is agreed, for example 10'),
      AnimatedBuilder(
        animation: Listenable.merge([amt, rateC]),
        builder: (context, _) {
          final a = parseAmount(amt.text) ?? 0, r = parseAmount(rateC.text) ?? 0;
          if (a <= 0 || r <= 0) return const SizedBox.shrink();
          final tot = roundMoney(a * (1 + r / 100));
          final mine = dir == 'owed';
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('${mine ? 'You will receive' : 'You will pay'} ${fmtMoney(tot, s.cur)} in total (${fmtMoney(tot - a, s.cur)} extra).', style: TextStyle(fontSize: 13, color: Tk.of(context).mut)),
          );
        },
      ),
      gap12,
      SelectField(label: 'Promised return / due date', value: longDate(due), onTap: () async {
        final r = await pickDate(ctx, due);
        if (r != null) setS(() => due = r);
      }),
      if (due.isNotEmpty) Align(alignment: Alignment.centerLeft, child: LinkText('Clear date', onTap: () => setS(() => due = ''))),
      gap12,
      Field(label: 'Note', controller: note, hint: 'Optional'),
      gap12,
      Seg(options: const [MapEntry('open', 'Open'), MapEntry('paid', 'Paid')], value: done ? 'paid' : 'open', onChanged: (v) => setS(() => done = v == 'paid')),
    ], onSave: (ctx) async {
      final a = parseAmount(amt.text);
      if (who.text.trim().isEmpty || a == null || a <= 0) {
        snack(ctx, 'Enter a name and an amount.');
        return false;
      }
      final x = d ?? Debt.create(dir: dir, who: 'x', amt: 1);
      x..dir = dir..who = who.text.trim()..amt = a..rate = parseAmount(rateC.text) ?? 0..due = due..note = note.text.trim()..done = done;
      await s.saveDebt(x);
      if (mounted) setState(() => tab = dir);
      return true;
    }, onDelete: d == null ? null : () => s.deleteDebt(d.id));
    who.dispose(); amt.dispose(); rateC.dispose(); note.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return StoreBuilder(
      store: s,
      builder: (context) {
        final t = Tk.of(context);
        final now = DateTime.now();
        final list = s.debts.where((d) => d.dir == tab).toList().asMap().entries.toList()
          ..sort((a, b) {
            if (a.value.done != b.value.done) return a.value.done ? 1 : -1;
            final c = (a.value.due.isEmpty ? '9' : a.value.due).compareTo(b.value.due.isEmpty ? '9' : b.value.due);
            return c != 0 ? c : a.key.compareTo(b.key);
          });
        final open = list.where((e) => !e.value.done).fold(0.0, (x, e) => x + e.value.total);
        return pageList([
          PageTitle('Debts', trailing: FilledButton(onPressed: () => _edit(), child: const Text('New'))),
          Seg(options: const [MapEntry('owed', 'Owed to me'), MapEntry('owe', 'I owe')], value: tab, onChanged: (v) => setState(() => tab = v)),
          gap12,
          PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tab == 'owed' ? 'Still to collect' : 'Still to pay', style: TextStyle(fontSize: 12.5, color: t.mut)),
            const SizedBox(height: 4),
            Text(fmtMoney(open, s.cur), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: t.ink)),
          ])),
          PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: list.isEmpty
              ? const Empty('Nothing here. Add a loan or borrowed money to get reminders.')
              : Column(children: [
                  for (var k = 0; k < list.length; k++) ...[
                    Builder(builder: (context) {
                      final d = list[k].value;
                      final n = d.due.isEmpty ? null : daysLeft(d.due, now);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          InkWell(
                            onTap: () => _edit(d: d),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(d.who, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: t.ink, decoration: d.done ? TextDecoration.lineThrough : null)),
                                const SizedBox(height: 2),
                                if (d.done) Text('Paid', style: TextStyle(fontSize: 12.5, color: t.inc))
                                else if (n == null) Text('No due date', style: TextStyle(fontSize: 12.5, color: t.mut))
                                else if (n < 0) overdueTag(context, -n)
                                else Text(n == 0 ? 'Due today' : 'Due ${dfmt(d.due)} \u00b7 $n day${n == 1 ? '' : 's'}', style: TextStyle(fontSize: 12.5, color: t.mut)),
                                if (d.rate > 0) Text('${fmtMoney(d.amt, s.cur)} + ${fmtNum(d.rate)}% return', style: TextStyle(fontSize: 12.5, color: t.mut)),
                                if (d.note.isNotEmpty) Text(d.note, style: TextStyle(fontSize: 12.5, color: t.mut)),
                              ])),
                              Text(fmtMoney(d.total, s.cur), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: t.ink)),
                            ]),
                          ),
                          if (!d.done) Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(children: [
                              if (d.dir == 'owed') ...[SmallBtn('Message', onTap: () => debtMessage(context, s, d)), const SizedBox(width: 8)],
                              SmallBtn(d.dir == 'owed' ? 'Received' : 'Paid', primary: true, onTap: () => settleSheet(context, s, d)),
                            ]),
                          ),
                        ]),
                      );
                    }),
                    if (k < list.length - 1) Divider(height: 1, color: t.line),
                  ],
                ])),
        ]);
      },
    );
  }
}

// ============================ PLANNED PAYMENTS ============================
Future<void> payPlanSheet(BuildContext context, Store s, Plan p) => buySheet(context, s, title: 'Confirm payment', amt: p.amt, cat: p.cat, sub: p.sub, acc: p.acc,
    onDone: (paid, acc, cat, sub, date) => s.payPlan(p, amt: paid, acc: acc, cat: cat, sub: sub, date: date, now: DateTime.now()));

class PlansPage extends StatelessWidget {
  const PlansPage({super.key, required this.s});
  final Store s;

  Future<void> _edit(BuildContext context, {Plan? p}) async {
    if (!await needAccount(context, s)) return;
    if (!context.mounted) return;
    final nameC = TextEditingController(text: p?.name ?? '');
    final amtC = TextEditingController(text: p == null ? '' : fmtNum(p.amt));
    final everyC = TextEditingController(text: '${p?.every ?? 30}');
    final remC = TextEditingController(text: '${p?.remind ?? 3}');
    var acc = p?.acc ?? s.accounts.first.id;
    var cat = p?.cat ?? (s.expCats.any((c) => c.name == 'Bills') ? 'Bills' : s.expCats.first.name);
    var sub = p?.sub ?? '';
    var date = p?.date ?? ymd(DateTime.now());
    var freq = p?.freq ?? 'monthly';
    await formSheet(context, title: p == null ? 'New planned payment' : 'Edit planned payment', fields: (ctx, setS) => [
      Field(label: 'What is it for?', controller: nameC, hint: 'Rent, school fees, loan installment'),
      gap12,
      Field(label: 'Amount (${s.cur})', controller: amtC, keyboard: const TextInputType.numberWithOptions(decimal: true)),
      gap12,
      SelectField(label: 'Pay from account', value: s.accName(acc), onTap: () async {
        final r = await pickOne(ctx, 'Account', [for (final x in s.accounts) MapEntry(x.id, x.name)], current: acc);
        if (r != null) setS(() => acc = r);
      }),
      gap12,
      SelectField(label: 'Category', value: cat, onTap: () async {
        final r = await pickOne(ctx, 'Category', [for (final x in s.expCats) MapEntry(x.name, x.name)], current: cat);
        if (r != null) setS(() { cat = r; sub = ''; });
      }),
      gap12,
      SelectField(label: 'Next payment date', value: longDate(date), onTap: () async {
        final r = await pickDate(ctx, date);
        if (r != null) setS(() => date = r);
      }),
      gap12,
      SelectField(label: 'Repeats', value: freqLabels[freq] ?? freq, onTap: () async {
        final r = await pickOne(ctx, 'Repeats', [for (final e in freqLabels.entries) MapEntry(e.key, e.value)], current: freq);
        if (r != null) setS(() => freq = r);
      }),
      if (freq == 'days') ...[gap12, Field(label: 'Every how many days', controller: everyC, keyboard: TextInputType.number)],
      gap12,
      Field(label: 'Remind me this many days before', controller: remC, keyboard: TextInputType.number),
    ], onSave: (ctx) async {
      final a = parseAmount(amtC.text);
      if (nameC.text.trim().isEmpty || a == null || a <= 0) {
        snack(ctx, 'Enter a name and an amount.');
        return false;
      }
      final x = p ?? Plan.create(name: 'x', amt: 1, acc: acc, cat: cat, date: date);
      x
        ..name = nameC.text.trim()..amt = a..acc = acc..cat = cat..sub = sub..date = date..freq = freq
        ..every = (int.tryParse(everyC.text.trim()) ?? 30) < 1 ? 1 : (int.tryParse(everyC.text.trim()) ?? 30)
        ..remind = int.tryParse(remC.text.trim()) ?? 3
        ..active = true;
      await s.savePlan(x);
      return true;
    }, onDelete: p == null ? null : () => s.deletePlan(p.id));
    nameC.dispose(); amtC.dispose(); everyC.dispose(); remC.dispose();
  }

  @override
  Widget build(BuildContext context) => StoreBuilder(
        store: s,
        builder: (context) {
          final t = Tk.of(context);
          final now = DateTime.now();
          final act = s.plans.where((p) => p.active).toList()..sort((a, b) => a.date.compareTo(b.date));
          final done = s.plans.where((p) => !p.active).toList();
          return pageList([
            PageTitle('Planned', trailing: FilledButton(onPressed: () => _edit(context), child: const Text('New'))),
            if (act.isEmpty) PCard(child: const Empty('No planned payments. Add rent, fees or installments and get reminded before they are due.')),
            for (final p in act)
              Builder(builder: (context) {
                final n = daysLeft(p.date, now);
                return PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  InkWell(
                    onTap: () => _edit(context, p: p),
                    child: Row(children: [
                      Expanded(child: Text(p.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink))),
                      Text(fmtMoney(p.amt, s.cur), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink)),
                    ]),
                  ),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if (n < 0) overdueTag(context, -n) else Text(n == 0 ? 'Due today' : 'Due ${dfmt(p.date)} \u00b7 in $n day${n == 1 ? '' : 's'}', style: TextStyle(fontSize: 12.5, color: t.mut)),
                    Text('\u00b7 ${freqLabels[p.freq] ?? p.freq} \u00b7 ${s.accName(p.acc)}', style: TextStyle(fontSize: 12.5, color: t.mut)),
                  ]),
                  gap12,
                  Row(children: [
                    SmallBtn('Mark paid', primary: true, onTap: () => payPlanSheet(context, s, p)),
                    if (p.freq != 'once') ...[
                      const SizedBox(width: 8),
                      SmallBtn('Skip this one', onTap: () async {
                        if (await confirmDialog(context, 'Skip this payment?', 'It moves to the next date without recording an expense.', yes: 'Skip')) await s.advancePlan(p, now);
                      }),
                    ],
                  ]),
                ]));
              }),
            if (done.isNotEmpty) ...[
              const SectionTitle('Completed one-time payments'),
              PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(children: [
                for (final p in done) InkWell(onTap: () => _edit(context, p: p), child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Row(children: [Expanded(child: Text(p.name, style: TextStyle(color: t.ink))), Text(fmtMoney(p.amt, s.cur), style: TextStyle(color: t.mut))]))),
              ])),
            ],
          ]);
        },
      );
}
