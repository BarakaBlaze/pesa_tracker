// Shopping lists and Reminders screens.
import 'package:flutter/material.dart';
import 'kit.dart';
import 'kit2.dart';
import 'domain.dart';
import 'model.dart';
import 'pages2.dart';
import 'store.dart';

// ============================ SHOPPING ============================
class ShoppingPage extends StatefulWidget {
  const ShoppingPage({super.key, required this.s});
  final Store s;
  @override
  State<ShoppingPage> createState() => _ShoppingPageState();
}

class _ShoppingPageState extends State<ShoppingPage> {
  String by = 'added';
  bool asc = true;
  final newList = TextEditingController();
  final Map<String, TextEditingController> nameC = {}, priceC = {};
  final Map<String, FocusNode> focus = {};

  TextEditingController _n(String id) => nameC.putIfAbsent(id, () => TextEditingController());
  TextEditingController _p(String id) => priceC.putIfAbsent(id, () => TextEditingController());
  FocusNode _f(String id) => focus.putIfAbsent(id, () => FocusNode());

  @override
  void dispose() {
    newList.dispose();
    for (final c in [...nameC.values, ...priceC.values]) {
      c.dispose();
    }
    for (final f in focus.values) {
      f.dispose();
    }
    super.dispose();
  }

  List<ShopItem> _sorted(List<ShopItem> a) {
    final m = asc ? 1 : -1;
    final x = a.asMap().entries.toList();
    x.sort((p, q) {
      if (p.value.done != q.value.done) return p.value.done ? 1 : -1;
      final r = by == 'name' ? p.value.name.toLowerCase().compareTo(q.value.name.toLowerCase()) : (by == 'price' ? p.value.price.compareTo(q.value.price) : p.key.compareTo(q.key));
      return r != 0 ? r * m : p.key.compareTo(q.key);
    });
    return x.map((e) => e.value).toList();
  }

  Future<void> _add(ShopList l) async {
    final n = _n(l.id).text.trim();
    if (n.isEmpty) {
      _f(l.id).requestFocus();
      return;
    }
    final p = parseAmount(_p(l.id).text);
    await widget.s.addItem(l, n, p == null || p < 0 ? 0 : p);
    _n(l.id).clear();
    _p(l.id).clear();
    _f(l.id).requestFocus();
  }

  Future<void> _tick(ShopList l, ShopItem i) async {
    final s = widget.s;
    if (i.done) {
      if (await confirmDialog(context, 'Mark as not bought?', 'The expense it created will be removed.', yes: 'Yes')) await s.unbuyItem(i);
      return;
    }
    await buySheet(context, s, title: 'Confirm the price you paid', amt: i.price, cat: 'Shopping', sub: '', acc: s.accounts.isEmpty ? '' : s.accounts.first.id,
        onDone: (paid, acc, cat, sub, date) => s.buyItem(i, paid: paid, acc: acc, cat: cat, sub: sub, date: date));
  }

  Future<void> _editItem(ShopList l, ShopItem i) async {
    final nc = TextEditingController(text: i.name), pc = TextEditingController(text: i.price > 0 ? fmtNum(i.price) : '');
    await formSheet(context, title: 'Edit item', fields: (ctx, _) => [
      Field(label: 'Item', controller: nc),
      gap12,
      Field(label: 'Expected price (${widget.s.cur})', controller: pc, keyboard: const TextInputType.numberWithOptions(decimal: true)),
    ], onSave: (ctx) async {
      if (nc.text.trim().isEmpty) {
        snack(ctx, 'Enter the item name.');
        return false;
      }
      i..name = nc.text.trim()..price = parseAmount(pc.text) ?? 0;
      await widget.s.commit();
      return true;
    }, onDelete: () => widget.s.deleteItem(l, i.id));
    nc.dispose();
    pc.dispose();
  }

  Future<void> _renameList(ShopList l) async {
    final c = TextEditingController(text: l.name);
    await formSheet(context, title: 'Rename list', fields: (ctx, _) => [Field(label: 'List name', controller: c)], onSave: (ctx) async {
      if (c.text.trim().isEmpty) {
        snack(ctx, 'Enter a name.');
        return false;
      }
      l.name = c.text.trim();
      await widget.s.commit();
      return true;
    }, onDelete: () => widget.s.deleteList(l.id));
    c.dispose();
  }

  Future<void> _create() async {
    final n = newList.text.trim();
    if (n.isEmpty) return;
    final l = ShopList.create(n);
    await widget.s.saveList(l);
    newList.clear();
    _f(l.id).requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return StoreBuilder(
      store: s,
      builder: (context) {
        final t = Tk.of(context);
        return pageList([
          const PageTitle('Shopping'),
          Row(children: [
            Expanded(child: TextField(controller: newList, style: TextStyle(color: t.ink), decoration: InputDecoration(hintText: 'New list name, e.g. Groceries', hintStyle: TextStyle(color: t.soft), filled: true, fillColor: t.card, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: t.line))),
              onSubmitted: (_) => _create())),
            const SizedBox(width: 8),
            FilledButton(onPressed: _create, style: FilledButton.styleFrom(minimumSize: const Size(0, 48)), child: const Text('Create')),
          ]),
          gap12,
          if (s.lists.isNotEmpty) Row(children: [
            Expanded(child: UnderTabs(options: const [MapEntry('added', 'Added'), MapEntry('name', 'Name'), MapEntry('price', 'Price')], value: by, onChanged: (v) => setState(() => by = v))),
            OutlinedButton(onPressed: () => setState(() => asc = !asc), child: Text(asc ? '\u2191 Ascending' : '\u2193 Descending')),
          ]),
          gap12,
          if (s.lists.isEmpty) PCard(child: const Empty('No lists yet. Create one above, then add the items you plan to buy.')),
          for (final l in s.lists)
            PCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: InkWell(onTap: () => _renameList(l), child: Text(l.name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: t.ink)))),
                Text('Still to buy ${fmtMoney(l.toBuy, s.cur)}', style: TextStyle(fontSize: 12.5, color: t.mut)),
              ]),
              for (final i in _sorted(l.items))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Row(children: [
                    GestureDetector(
                      onTap: () => _tick(l, i),
                      child: Container(
                        width: 28, height: 28,
                        decoration: BoxDecoration(color: i.done ? brand : t.card, borderRadius: BorderRadius.circular(8), border: Border.all(color: i.done ? brand : t.line, width: 2)),
                        child: i.done ? const Icon(Icons.check, size: 18, color: Colors.white) : null,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: InkWell(onTap: () => _editItem(l, i), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i.name, style: TextStyle(fontSize: 14.5, color: t.ink, decoration: i.done ? TextDecoration.lineThrough : null)),
                      if (i.done && i.paid != i.price) Text('Planned ${fmtMoney(i.price, s.cur)}', style: TextStyle(fontSize: 12, color: t.mut)),
                    ]))),
                    Text(fmtMoney(i.done ? i.paid : i.price, s.cur), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: t.ink)),
                  ]),
                ),
              gap12,
              Row(children: [
                Expanded(child: TextField(controller: _n(l.id), focusNode: _f(l.id), style: TextStyle(color: t.ink), onSubmitted: (_) => _add(l), decoration: InputDecoration(hintText: 'Add an item', hintStyle: TextStyle(color: t.soft), isDense: true, filled: true, fillColor: t.card, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: t.line))))),
                const SizedBox(width: 8),
                SizedBox(width: 112, child: TextField(controller: _p(l.id), keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: const [MoneyFormatter()], style: TextStyle(color: t.ink), onSubmitted: (_) => _add(l), decoration: InputDecoration(hintText: 'Price', hintStyle: TextStyle(color: t.soft), isDense: true, filled: true, fillColor: t.card, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: t.line))))),
                const SizedBox(width: 8),
                FilledButton(onPressed: () => _add(l), style: FilledButton.styleFrom(minimumSize: const Size(44, 44), padding: EdgeInsets.zero), child: const Icon(Icons.add)),
              ]),
            ])),
        ]);
      },
    );
  }
}

// ============================ REMINDERS ============================
String _when(int n) => n < 0 ? '${-n} day${n == -1 ? '' : 's'} overdue' : (n == 0 ? 'Due today' : 'In $n day${n == 1 ? '' : 's'}');

class ReminderRow extends StatelessWidget {
  const ReminderRow({super.key, required this.s, required this.x});
  final Store s;
  final Reminder x;
  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    final w = _when(x.n);
    Widget head(String title, String amount, String sub, List<Widget> actions) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: t.ink))),
              Text(amount, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: t.ink)),
            ]),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(fontSize: 12.5, color: x.n < 0 ? t.exp : t.mut)),
            if (actions.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: actions)),
          ]),
        );
    if (x.kind == 'budget') return head('${x.cat} budget', '${jsRound(x.pct)}%', x.pct >= 100 ? 'Limit exceeded this month' : 'Close to the limit this month', []);
    if (x.kind == 'plan') {
      final p = x.p!;
      return head(p.name, fmtMoney(p.amt, s.cur), 'Planned payment \u00b7 $w', [SmallBtn('Paid', primary: true, onTap: () => payPlanSheet(context, s, p))]);
    }
    final d = x.d!, own = x.kind == 'collect';
    return head(own ? 'Ask ${d.who} to pay back' : 'Pay ${d.who}', fmtMoney(d.total, s.cur), '${own ? 'Promised' : 'Due'} ${dfmt(d.due)} \u00b7 $w', [
      if (own) ...[SmallBtn('Message', onTap: () => debtMessage(context, s, d)), const SizedBox(width: 8)],
      SmallBtn(own ? 'Received' : 'Paid', primary: true, onTap: () => settleSheet(context, s, d)),
    ]);
  }
}

class RemindersPage extends StatelessWidget {
  const RemindersPage({super.key, required this.s});
  final Store s;
  @override
  Widget build(BuildContext context) => StoreBuilder(
        store: s,
        builder: (context) {
          final t = Tk.of(context);
          final now = DateTime.now();
          final r = s.reminders(now), up = s.upcoming(now);
          Widget list(List<Reminder> l, String empty) => PCard(padding: const EdgeInsets.symmetric(horizontal: 16), child: l.isEmpty ? Empty(empty) : Column(children: [
                for (var k = 0; k < l.length; k++) ...[ReminderRow(s: s, x: l[k]), if (k < l.length - 1) Divider(height: 1, color: t.line)],
              ]));
          return pageList([
            const SectionTitle('Needs attention'),
            list(r, 'Nothing due right now.'),
            const SectionTitle('Coming up in 30 days'),
            list(up, 'Nothing coming up.'),
            Text('Set a promised return date on money you lent in Debts and it will show up here. Phone notifications are set in Settings, Notifications.', style: TextStyle(fontSize: 12.5, color: t.mut)),
          ]);
        },
      );
}
