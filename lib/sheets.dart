// Bottom sheets: add/edit transaction and add/edit account.
import 'dart:io';
import 'package:flutter/material.dart';
import 'platform.dart';
import 'kit.dart';
import 'model.dart';
import 'store.dart';

const RoundedRectangleBorder _sheetShape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)));

/// When there is no account yet: a clear prompt with a button, instead of a message. Returns true once an account exists.
Future<bool> needAccount(BuildContext context, Store s) async {
  if (s.accounts.isNotEmpty) return true;
  final t = Tk.of(context);
  final add = await showDialog<bool>(
    context: context,
    builder: (c) => Dialog(
      backgroundColor: t.card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(color: t.accL, borderRadius: BorderRadius.circular(16)),
            child: Icon(Icons.account_balance_wallet_outlined, size: 26, color: t.acc),
          ),
          const SizedBox(height: 16),
          Text('Add an account first', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: t.ink)),
          const SizedBox(height: 8),
          Text('Records are saved to an account, such as Cash, CRDB, NMB or M-Pesa. It takes a few seconds.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.4, color: t.mut)),
          const SizedBox(height: 20),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add account'))),
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
        ]),
      ),
    ),
  );
  if (add != true || !context.mounted) return false;
  await showAccountSheet(context, s);
  return s.accounts.isNotEmpty;
}

Future<void> showTxSheet(BuildContext context, Store s, {Tx? edit}) async {
  if (!await needAccount(context, s)) return;
  if (!context.mounted) return;
  var type = edit?.type ?? 'expense';
  var acc = edit?.acc ?? s.accounts.first.id;
  var to = edit?.to.isNotEmpty == true ? edit!.to : (s.accounts.length > 1 ? s.accounts[1].id : s.accounts.first.id);
  var cat = edit != null && edit.type != 'transfer' ? edit.cat : s.expCats.first.name;
  var sub = edit?.sub ?? '';
  var date = edit?.date ?? ymd(DateTime.now());
  final amtC = TextEditingController(text: edit == null ? '' : fmtNum(edit.amt));
  final noteC = TextEditingController(text: edit?.note ?? '');
  final atts = <Map<String, dynamic>>[
    if (edit != null && edit.j['att'] is List) for (final e in (edit.j['att'] as List).whereType<Map>()) Map<String, dynamic>.from(e)
  ];
  final added = <String>[], removed = <String>[];
  var saved = false;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Tk.of(context).card,
    shape: _sheetShape,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final t = Tk.of(ctx);
      final catNames = s.catsFor(type).map((c) => c.name).toList();
      if (type != 'transfer' && !catNames.contains(cat)) cat = catNames.first;
      final subNames = type == 'expense' ? s.subsOf(cat) : <String>[];

      Future<void> save() async {
        final a = double.tryParse(amtC.text.replaceAll(',', '.').trim());
        if (a == null || a <= 0) {
          snack(ctx, 'Enter an amount greater than 0.');
          return;
        }
        if (type == 'transfer' && acc == to) {
          snack(ctx, 'Choose two different accounts.');
          return;
        }
        final tx = edit ?? Tx.create();
        tx
          ..type = type
          ..amt = a
          ..cat = type == 'transfer' ? 'Transfer' : cat
          ..sub = type == 'expense' ? sub : ''
          ..date = date
          ..acc = acc
          ..to = type == 'transfer' ? to : ''
          ..note = noteC.text.trim();
        tx.j['att'] = atts;
        for (final id in removed) {
          _rm(id);
        }
        saved = true;
        Navigator.pop(ctx);
        if (edit == null) {
          await s.addTx(tx);
        } else {
          await s.updateTx(tx);
        }
      }

      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(edit == null ? 'Add transaction' : 'Edit transaction', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: t.ink)),
              const SizedBox(height: 14),
              Seg(
                options: const [MapEntry('expense', 'Expense'), MapEntry('income', 'Income'), MapEntry('transfer', 'Transfer')],
                value: type,
                onChanged: (v) => setS(() {
                  type = v;
                  sub = '';
                }),
              ),
              const SizedBox(height: 14),
              Field(label: 'Amount (${s.cur})', controller: amtC, keyboard: const TextInputType.numberWithOptions(decimal: true), hint: '0', big: true),
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: SelectField(
                    label: type == 'transfer' ? 'From account' : (type == 'income' ? 'Deposit to account' : 'Paid from account'),
                    value: s.accName(acc),
                    onTap: () async {
                      final r = await pickOne(ctx, 'Account', [for (final a in s.accounts) MapEntry(a.id, a.name)], current: acc);
                      if (r != null) setS(() => acc = r);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: type == 'transfer'
                      ? SelectField(
                          label: 'To account',
                          value: s.accName(to),
                          onTap: () async {
                            final r = await pickOne(ctx, 'To account', [for (final a in s.accounts) MapEntry(a.id, a.name)], current: to);
                            if (r != null) setS(() => to = r);
                          },
                        )
                      : SelectField(
                          label: 'Category',
                          value: cat,
                          onTap: () async {
                            final r = await pickOne(ctx, 'Category', [for (final n in catNames) MapEntry(n, n)], current: cat);
                            if (r != null) {
                              setS(() {
                                cat = r;
                                sub = '';
                              });
                            }
                          },
                        ),
                ),
              ]),
              if (type == 'expense' && subNames.isNotEmpty) ...[
                const SizedBox(height: 12),
                SelectField(
                  label: 'Subcategory',
                  value: sub.isEmpty ? 'No subcategory' : sub,
                  onTap: () async {
                    final r = await pickOne(ctx, 'Subcategory', [const MapEntry('', 'No subcategory'), for (final n in subNames) MapEntry(n, n)], current: sub);
                    if (r != null) setS(() => sub = r);
                  },
                ),
              ],
              const SizedBox(height: 12),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: SelectField(
                    label: 'Date',
                    value: dfmt(date) + ' ' + date.substring(0, 4),
                    onTap: () async {
                      final init = DateTime.tryParse(date) ?? DateTime.now();
                      final r = await showDatePicker(context: ctx, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(2100));
                      if (r != null) setS(() => date = ymd(r));
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Field(label: 'Note', controller: noteC, hint: 'Optional')),
              ]),
              const SizedBox(height: 12),
              attachSection(ctx, atts, () async {
                if (atts.length >= 3) {
                  snack(ctx, 'You can attach up to 3 images.');
                  return;
                }
                final id = uid() + uid();
                final r = await Plat.pickImage(id);
                if (r != null) {
                  added.add(id);
                  setS(() => atts.add({'id': id, 'name': 'image.jpg'}));
                }
              }, (k) {
                final id = toStr(atts[k]['id']);
                setS(() => atts.removeAt(k));
                if (added.remove(id)) {
                  _rm(id);
                } else {
                  removed.add(id);
                }
              }),
              const SizedBox(height: 20),
              Row(children: [
                if (edit != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: OutlinedButton(
                      onPressed: () async {
                        if (await confirmDialog(ctx, 'Delete this transaction?', 'This cannot be undone.')) {
                          for (final a in (edit.j['att'] is List ? edit.j['att'] as List : const [])) {
                            if (a is Map) _rm(toStr(a['id']));
                          }
                          Navigator.pop(ctx);
                          await s.deleteTx(edit.id);
                        }
                      },
                      style: OutlinedButton.styleFrom(foregroundColor: t.exp, minimumSize: const Size(0, 48)),
                      child: const Text('Delete'),
                    ),
                  ),
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx), style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)), child: const Text('Cancel'))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton(onPressed: save, style: FilledButton.styleFrom(minimumSize: const Size(0, 48)), child: const Text('Save'))),
              ]),
            ]),
          ),
        ),
      );
    }),
  );
  if (!saved) {
    for (final id in added) {
      _rm(id);
    }
  }
  amtC.dispose();
  noteC.dispose();
}

Future<void> showAccountSheet(BuildContext context, Store s, {Account? edit}) async {
  var color = edit?.color ?? palette[s.accounts.length % palette.length];
  final nameC = TextEditingController(text: edit?.name ?? '');
  final openC = TextEditingController(text: edit == null ? '' : fmtNum(edit.open));

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Tk.of(context).card,
    shape: _sheetShape,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final t = Tk.of(ctx);
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(edit == null ? 'New account' : 'Edit account', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: t.ink)),
              const SizedBox(height: 14),
              Field(label: 'Account name', controller: nameC, hint: 'Cash, CRDB, NMB, M-Pesa'),
              const SizedBox(height: 12),
              Field(label: 'Starting balance (${s.cur})', controller: openC, keyboard: const TextInputType.numberWithOptions(decimal: true, signed: true), hint: 'What it holds today'),
              if (edit != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Balance now: ${fmtMoney(s.accBal(edit.id), s.cur)}', style: TextStyle(fontSize: 12.5, color: t.mut))),
              const SizedBox(height: 14),
              Text('Color', style: TextStyle(fontSize: 12.5, color: t.mut, fontWeight: FontWeight.w500)),
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final c in palette)
                  GestureDetector(
                    onTap: () => setS(() => color = c),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: hexColor(c), shape: BoxShape.circle, border: Border.all(color: color == c ? t.ink : Colors.transparent, width: 2.5)),
                      child: color == c ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                    ),
                  ),
              ]),
              const SizedBox(height: 20),
              Row(children: [
                if (edit != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: OutlinedButton(
                      onPressed: () async {
                        if (s.accountUsed(edit.id)) {
                          snack(ctx, 'This account has transactions, so it can\u2019t be deleted.');
                          return;
                        }
                        if (await confirmDialog(ctx, 'Delete this account?', 'This cannot be undone.')) {
                          Navigator.pop(ctx);
                          await s.deleteAccount(edit.id);
                        }
                      },
                      style: OutlinedButton.styleFrom(foregroundColor: t.exp, minimumSize: const Size(0, 48)),
                      child: const Text('Delete'),
                    ),
                  ),
                Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx), style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)), child: const Text('Cancel'))),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed: () async {
                      final n = nameC.text.trim();
                      if (n.isEmpty) {
                        snack(ctx, 'Enter an account name.');
                        return;
                      }
                      final open = double.tryParse(openC.text.replaceAll(',', '.').trim()) ?? 0;
                      final a = edit ?? Account.create(name: n);
                      a
                        ..name = n
                        ..open = open
                        ..color = color;
                      Navigator.pop(ctx);
                      await s.saveAccount(a);
                    },
                    child: const Text('Save'),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      );
    }),
  );
  nameC.dispose();
  openC.dispose();
}

void _rm(String id) {
  try {
    File(Plat.attPath(id)).deleteSync();
  } catch (_) {}
}

/// Row of small picture thumbnails with an add button (up to 3 pictures per transaction).
Widget attachSection(BuildContext context, List<Map<String, dynamic>> atts, VoidCallback onAdd, void Function(int) onRemove) {
  final t = Tk.of(context);
  Widget thumb(int k) {
    final id = toStr(atts[k]['id']);
    return Stack(clipBehavior: Clip.none, children: [
      GestureDetector(
        onTap: () => showDialog<void>(
          context: context,
          builder: (c) => Dialog(
            backgroundColor: Colors.black,
            insetPadding: const EdgeInsets.all(12),
            child: GestureDetector(onTap: () => Navigator.pop(c), child: InteractiveViewer(child: Image.file(File(Plat.attPath(id)), fit: BoxFit.contain, errorBuilder: (c, e, s) => const Padding(padding: EdgeInsets.all(40), child: Icon(Icons.broken_image, color: Colors.white))))),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.file(File(Plat.attPath(id)), width: 72, height: 72, fit: BoxFit.cover, errorBuilder: (c, e, s) => Container(width: 72, height: 72, color: t.hov, child: Icon(Icons.broken_image, color: t.mut))),
        ),
      ),
      Positioned(
        top: -6,
        right: -6,
        child: GestureDetector(onTap: () => onRemove(k), child: Container(width: 22, height: 22, decoration: const BoxDecoration(color: Color(0x99000000), shape: BoxShape.circle), child: const Icon(Icons.close, size: 14, color: Colors.white))),
      ),
    ]);
  }

  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('Attachment (optional)', style: TextStyle(fontSize: 12.5, color: t.mut, fontWeight: FontWeight.w500)),
    const SizedBox(height: 8),
    Wrap(spacing: 12, runSpacing: 12, children: [
      for (var k = 0; k < atts.length; k++) thumb(k),
      if (atts.length < 3)
        GestureDetector(
          onTap: onAdd,
          child: Container(width: 72, height: 72, decoration: BoxDecoration(color: t.accL, borderRadius: BorderRadius.circular(12), border: Border.all(color: brand)), child: Icon(Icons.add_photo_alternate_outlined, color: t.acc)),
        ),
    ]),
  ]);
}
