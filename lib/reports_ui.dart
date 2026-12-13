// Reports screen: charts, cash flow, spending, budget, goals, debts, net worth.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'kit.dart';
import 'kit2.dart';
import 'domain.dart';
import 'model.dart';
import 'pages2.dart';
import 'reports.dart';
import 'sheets.dart';
import 'store.dart';

class DonutPainter extends CustomPainter {
  DonutPainter(this.values, this.colors, this.progress);
  final List<double> values;
  final List<Color> colors;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold(0.0, (a, b) => a + b);
    if (total <= 0) return;
    final rect = Rect.fromLTWH(9, 9, size.width - 18, size.height - 18);
    var start = -math.pi / 2;
    var remaining = progress * 2 * math.pi;
    for (var i = 0; i < values.length; i++) {
      final full = values[i] / total * 2 * math.pi;
      final sw = math.min(full, remaining);
      if (sw > 0) {
        canvas.drawArc(rect, start, sw, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 18..color = colors[i]);
      }
      remaining -= sw;
      start += full;
    }
  }

  @override
  bool shouldRepaint(DonutPainter old) => old.progress != progress || old.values != values;
}

Widget _kv(BuildContext context, String l, String v, {Color? c, bool bold = false}) {
  final t = Tk.of(context);
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [
      Expanded(child: Text(l, style: TextStyle(fontSize: 14, color: t.ink))),
      Text(v, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w700 : FontWeight.w600, color: c ?? t.ink)),
    ]),
  );
}

Widget _stat(BuildContext context, String label, String value, {Color? c}) {
  final t = Tk.of(context);
  return Expanded(child: PCard(margin: EdgeInsets.zero, padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(label, style: TextStyle(fontSize: 12, color: t.mut)),
    const SizedBox(height: 2),
    Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c ?? t.ink)),
  ])));
}

Widget _stats(BuildContext context, List<Widget> a) => Padding(padding: const EdgeInsets.only(bottom: 12), child: Row(children: [for (var i = 0; i < a.length; i++) ...[if (i > 0) const SizedBox(width: 10), a[i]]]));

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.s});
  final Store s;
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String tab = 'charts', per = 'month';
  int off = 0;
  static const tabs = [MapEntry('charts', 'Charts'), MapEntry('flow', 'Cash flow'), MapEntry('spend', 'Spending'), MapEntry('budget', 'Budget'), MapEntry('goals', 'Goals'), MapEntry('debts', 'Debts'), MapEntry('nw', 'Net worth')];
  static const pers = [MapEntry('day', 'Day'), MapEntry('week', 'Week'), MapEntry('month', 'Month'), MapEntry('quarter', 'Quarter'), MapEntry('year', 'Year'), MapEntry('all', 'All')];

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return StoreBuilder(
      store: s,
      builder: (context) {
        final now = DateTime.now();
        final r = rng(per, off, now, firstDate: s.firstDate);
        final snap = tab == 'goals' || tab == 'debts' || tab == 'nw';
        return pageList([
          const PageTitle('Reports'),
          UnderTabs(options: tabs, value: tab, onChanged: (v) => setState(() => tab = v)),
          gap8,
          if (!snap) ...[
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              UnderTabs(options: pers, value: per, onChanged: (v) => setState(() { per = v; off = 0; })),
              if (per != 'all') monthNav(context, r.label, () => setState(() => off--), () => setState(() => off++)),
            ]),
            gap12,
          ],
          if (tab == 'charts') ..._charts(context, s, r, now),
          if (tab == 'flow') ..._flow(context, s, r, now),
          if (tab == 'spend') ..._spend(context, s, now),
          if (tab == 'budget') ..._budget(context, s, r, now),
          if (tab == 'goals') ..._goals(context, s, now),
          if (tab == 'debts') ..._debts(context, s, now),
          if (tab == 'nw') ..._nw(context, s, now),
        ]);
      },
    );
  }

  List<Widget> _charts(BuildContext context, Store s, Range r, DateTime now) {
    final t = Tk.of(context);
    final ts = s.txIn(r), rows = donutRows(ts), tot = rows.fold(0.0, (a, e) => a + e.value);
    final bk = buckets(r, per, now, ts);
    final cols = [for (var i = 0; i < rows.length; i++) rows[i].key == 'Others' ? const Color(0xFF6B7A74) : hexColor(s.catColor(rows[i].key))];
    final mx = bk.fold(1.0, (m, b) => math.max(m, math.max(b.inc, b.exp)));
    final step = bk.length > 14 ? 5 : 1;
    return [
      _stats(context, [_stat(context, 'Income', fmtMoney(s.inc(ts), s.cur), c: t.inc), _stat(context, 'Spent', fmtMoney(s.exs(ts), s.cur), c: t.exp)]),
      const SectionTitle('Spending by category'),
      PCard(child: rows.isEmpty ? const Empty('No spending in this period.') : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => SizedBox(width: 120, height: 120, child: CustomPaint(painter: DonutPainter([for (final e in rows) e.value], cols, v))),
        ),
        const SizedBox(width: 14),
        Expanded(child: Column(children: [
          for (var i = 0; i < rows.length; i++)
            Padding(padding: const EdgeInsets.only(bottom: 5), child: Row(children: [
              Container(width: 10, height: 10, margin: const EdgeInsets.only(right: 8), decoration: BoxDecoration(color: cols[i], shape: BoxShape.circle)),
              Expanded(child: Text(rows[i].key, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: t.ink))),
              Text('${jsRound(rows[i].value / tot * 100)}%', style: TextStyle(fontSize: 13, color: t.mut)),
            ])),
        ])),
      ])),
      if (bk.isNotEmpty) ...[
        const SectionTitle('Income and spending over time'),
        PCard(child: Column(children: [
          SizedBox(height: 120, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final b in bk)
              Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: _bar(b.inc / mx, t.inc)),
                Expanded(child: _bar(b.exp / mx, t.exp)),
              ]))),
          ])),
          const SizedBox(height: 4),
          Row(children: [for (var i = 0; i < bk.length; i++) Expanded(child: Text(i % step == 0 ? bk[i].label : '', textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.visible, softWrap: false, style: TextStyle(fontSize: 10, color: t.mut)))]),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: Text('Green is income, red is spending.', style: TextStyle(fontSize: 12.5, color: t.mut))),
        ])),
      ],
    ];
  }

  Widget _bar(double frac, Color c) => TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: frac),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Align(alignment: Alignment.bottomCenter, child: Container(height: math.max(2.0, 120 * v), decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.vertical(top: Radius.circular(3))))),
      );

  List<Widget> _flow(BuildContext context, Store s, Range r, DateTime now) {
    final t = Tk.of(context), f = flow(s, r, per, now);
    String m(double v) => fmtMoney(v, s.cur);
    return [
      PCard(child: Column(children: [
        _kv(context, 'Opening balance', m(f.op)),
        _kv(context, '+ Income', m(f.inc), c: t.inc),
        _kv(context, '\u2212 Spending', m(f.exp), c: t.exp),
        Divider(color: t.line),
        _kv(context, 'Closing balance', m(f.close), bold: true),
      ])),
      _stats(context, [_stat(context, 'Net cash flow', m(f.inc - f.exp), c: f.inc - f.exp < 0 ? t.exp : t.inc), _stat(context, 'Savings rate', f.rate)]),
      if (f.accs.isNotEmpty) ...[
        const SectionTitle('By account (transfers included)'),
        PCard(child: Column(children: [for (final a in f.accs) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a.name, style: TextStyle(fontWeight: FontWeight.w600, color: t.ink)), Text('In ${m(a.inn)} \u00b7 Out ${m(a.out)}', style: TextStyle(fontSize: 12.5, color: t.mut))])),
          Text(m(a.net), style: TextStyle(fontWeight: FontWeight.w600, color: a.net < 0 ? t.exp : t.inc)),
        ]))])),
      ],
      if (f.buckets.isNotEmpty && f.buckets.length <= 12) ...[
        SectionTitle('Net cash flow by ${per == 'week' ? 'day' : 'month'}'),
        PCard(child: Column(children: [for (final b in f.buckets) _kv(context, b.label, m(b.inc - b.exp), c: b.inc - b.exp < 0 ? t.exp : t.inc)])),
      ],
    ];
  }

  List<Widget> _spend(BuildContext context, Store s, DateTime now) {
    final t = Tk.of(context), sp = spending(s, per, off, now);
    String m(double v) => fmtMoney(v, s.cur);
    return [
      PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Total spent', style: TextStyle(fontSize: 12.5, color: t.mut)),
        const SizedBox(height: 4),
        Text(m(sp.total), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: t.ink)),
        if (sp.change.isNotEmpty) Text(sp.change, style: TextStyle(fontSize: 12.5, color: t.mut)),
      ])),
      _stats(context, [_stat(context, 'Daily average', m(sp.dailyAvg)), _stat(context, 'Expenses recorded', '${sp.count}')]),
      const SectionTitle('By category'),
      PCard(child: sp.cats.isEmpty ? const Empty('No spending in this period.') : Column(children: [
        for (final e in sp.cats)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(e.key, style: TextStyle(fontWeight: FontWeight.w600, color: t.ink))), Text('${m(e.value)} \u00b7 ${jsRound(e.value / sp.total * 100)}%', style: TextStyle(color: t.ink))]),
            gap8,
            Bar(value: e.value / sp.total),
            for (final x in sp.subs[e.key] ?? const <MapEntry<String, double>>[]) Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [Expanded(child: Text(x.key, style: TextStyle(fontSize: 12.5, color: t.mut))), Text(m(x.value), style: TextStyle(fontSize: 12.5, color: t.mut))])),
          ])),
      ])),
      const SectionTitle('Largest expenses'),
      PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: sp.top.isEmpty ? const Empty('Nothing to show.') : Column(children: [
        for (var k = 0; k < sp.top.length; k++) ...[TxRow(s: s, t: sp.top[k], onTap: () => showTxSheet(context, s, edit: sp.top[k])), if (k < sp.top.length - 1) Divider(height: 1, color: t.line)],
      ])),
    ];
  }

  List<Widget> _budget(BuildContext context, Store s, Range r, DateTime now) {
    final t = Tk.of(context);
    if (s.budgets.isEmpty) return [const PCard(child: Empty('No budgets yet. Set monthly limits in the Budget tab.'))];
    final b = budgetReport(s, r, per, now);
    String m(double v) => fmtMoney(v, s.cur);
    return [
      PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Budgeted spending used', style: TextStyle(fontSize: 12.5, color: t.mut)),
        const SizedBox(height: 4),
        Text(m(b.spent), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: t.ink)),
        Text('of ${m(b.limit)}', style: TextStyle(color: t.mut)),
        const SizedBox(height: 4),
        Text(b.over > 0 ? '${b.over} categor${b.over > 1 ? 'ies' : 'y'} over budget' : 'All categories within budget', style: TextStyle(fontSize: 12.5, color: b.over > 0 ? t.exp : t.mut)),
      ])),
      PCard(child: Column(children: [
        for (final w in b.rows)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Expanded(child: Text(w.cat, style: TextStyle(fontWeight: FontWeight.w600, color: t.ink))), Text('${m(w.spent)} / ${m(w.limit)}', style: TextStyle(color: w.spent > w.limit ? t.exp : t.mut))]),
            gap8,
            Bar(value: w.limit > 0 ? w.spent / w.limit : 0, color: barColor(context, w.pct)),
            Text(w.spent > w.limit ? 'Over by ${m(w.spent - w.limit)}' : 'Remaining ${m(w.limit - w.spent)}', style: TextStyle(fontSize: 12.5, color: t.mut)),
          ])),
      ])),
      if (b.unbudgeted.isNotEmpty) ...[
        const SectionTitle('Spending with no budget'),
        PCard(child: Column(children: [for (final e in b.unbudgeted) _kv(context, e.key, m(e.value))])),
      ],
      Text('Monthly limits are scaled to the period you picked.', style: TextStyle(fontSize: 12.5, color: t.mut)),
    ];
  }

  List<Widget> _goals(BuildContext context, Store s, DateTime now) {
    final t = Tk.of(context);
    if (s.goals.isEmpty) return [const PCard(child: Empty('No goals yet. Add one in Goals.'))];
    String m(double v) => fmtMoney(v, s.cur);
    return [
      PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Saved across all goals', style: TextStyle(fontSize: 12.5, color: t.mut)),
        const SizedBox(height: 4),
        Text(m(s.goals.fold(0.0, (x, g) => x + g.saved)), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: t.ink)),
        Text('of ${m(s.goals.fold(0.0, (x, g) => x + g.target))}', style: TextStyle(color: t.mut)),
      ])),
      for (final g in s.goals)
        PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(g.name, style: TextStyle(fontWeight: FontWeight.w600, color: t.ink))), Text('${jsRound(math.min(100.0, g.saved / g.target * 100))}%', style: TextStyle(fontWeight: FontWeight.w700, color: t.ink))]),
          gap8,
          Bar(value: g.saved / g.target),
          const SizedBox(height: 6),
          Text('Remaining ${m(math.max(0.0, g.target - g.saved))}', style: TextStyle(fontSize: 12.5, color: t.mut)),
          Text(goalNote(g, now, s.cur), style: TextStyle(fontSize: 12.5, color: t.mut)),
        ])),
    ];
  }

  List<Widget> _debts(BuildContext context, Store s, DateTime now) {
    final t = Tk.of(context);
    if (s.debts.isEmpty) return [const PCard(child: Empty('No debts recorded. Add loans and borrowed money in Debts.'))];
    final d = debtReport(s, now);
    String m(double v) => fmtMoney(v, s.cur);
    return [
      _stats(context, [_stat(context, 'Owed to me', m(d.owed), c: t.inc), _stat(context, 'I owe', m(d.owe), c: t.exp)]),
      PCard(child: Column(children: [
        _kv(context, 'Net position', m(d.net), c: d.net < 0 ? t.exp : t.inc),
        _kv(context, 'Overdue items', '${d.overdue} (${m(d.overdueAmt)})', c: d.overdue > 0 ? t.exp : null),
        _kv(context, 'Settled so far', '${d.settled} (${m(d.settledAmt)})'),
      ])),
      const SectionTitle('Open items'),
      PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: d.open.isEmpty ? const Empty('Everything is settled.') : Column(children: [
        for (var k = 0; k < d.open.length; k++) ...[
          Builder(builder: (context) {
            final x = d.open[k];
            final n = x.due.isEmpty ? null : daysLeft(x.due, now);
            return Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(x.who, style: TextStyle(fontWeight: FontWeight.w600, color: t.ink)),
                Text('${x.dir == 'owed' ? 'Owes you' : 'You owe'} \u00b7 ${n == null ? 'No due date' : (n < 0 ? '${-n} day${n == -1 ? '' : 's'} overdue' : (n == 0 ? 'Due today' : 'Due in $n day${n == 1 ? '' : 's'}'))}', style: TextStyle(fontSize: 12.5, color: n != null && n < 0 ? t.exp : t.mut)),
              ])),
              Text(m(x.total), style: TextStyle(fontWeight: FontWeight.w600, color: t.ink)),
            ]));
          }),
          if (k < d.open.length - 1) Divider(height: 1, color: t.line),
        ],
      ])),
    ];
  }

  List<Widget> _nw(BuildContext context, Store s, DateTime now) {
    final t = Tk.of(context), n = netWorth(s, now);
    String m(double v) => fmtMoney(v, s.cur);
    final mx = n.monthEnd.fold(1.0, (a, e) => math.max(a, e.value));
    return [
      PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Net worth', style: TextStyle(fontSize: 12.5, color: t.mut)),
        const SizedBox(height: 4),
        Text(m(n.total), style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: t.ink)),
      ])),
      const SectionTitle('Assets'),
      PCard(child: Column(children: [for (final a in s.accounts) _kv(context, a.name, m(s.accBal(a.id))), _kv(context, 'Money owed to me', m(n.receivable))])),
      const SectionTitle('Liabilities'),
      PCard(child: _kv(context, 'Money I owe', m(n.payable), c: t.exp)),
      const SectionTitle('Account balances at month end'),
      PCard(child: Column(children: [
        for (final e in n.monthEnd) Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(children: [
          Row(children: [Expanded(child: Text(e.key, style: TextStyle(color: t.ink))), Text(m(e.value), style: TextStyle(fontWeight: FontWeight.w600, color: t.ink))]),
          gap8,
          Bar(value: e.value <= 0 ? 0 : e.value / mx),
        ])),
        Align(alignment: Alignment.centerLeft, child: Text('Accounts only. Debts have no history, so they are not included here.', style: TextStyle(fontSize: 12.5, color: t.mut))),
      ])),
    ];
  }
}
