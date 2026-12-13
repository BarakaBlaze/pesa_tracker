// More shared widgets: badges, progress bars, tabs, form sheets, purchase confirmation.
import 'package:flutter/material.dart';
import 'kit.dart';
import 'money.dart';
export 'money.dart' show parseAmount, groupDigits;
import 'sheets.dart';
import 'model.dart';
import 'store.dart';

const RoundedRectangleBorder sheetShape = RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)));
const SizedBox gap8 = SizedBox(height: 8);
const SizedBox gap12 = SizedBox(height: 12);

class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, required this.fg, required this.bg});
  final String text;
  final Color fg, bg;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
        child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg)),
      );
}

Widget overdueTag(BuildContext context, int days) {
  final t = Tk.of(context);
  return Tag('$days day${days == 1 ? '' : 's'} overdue', fg: t.exp, bg: const Color(0x1FD63163));
}

/// Progress bar that grows when it first appears.
class Bar extends StatelessWidget {
  const Bar({super.key, required this.value, this.color});
  final double value; // 0..1
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Container(
        height: 8,
        decoration: BoxDecoration(color: t.line, borderRadius: BorderRadius.circular(99)),
        child: Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: v, child: Container(decoration: BoxDecoration(color: color ?? brand, borderRadius: BorderRadius.circular(99))))),
      ),
    );
  }
}

Color barColor(BuildContext context, double pct) => pct > 100 ? Tk.of(context).exp : (pct > 80 ? const Color(0xFFB45309) : brand);

class UnderTabs extends StatelessWidget {
  const UnderTabs({super.key, required this.options, required this.value, required this.onChanged});
  final List<MapEntry<String, String>> options;
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final x in options)
          GestureDetector(
            onTap: () => onChanged(x.key),
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: value == x.key ? brand : Colors.transparent, width: 2))),
              child: Text(x.value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: value == x.key ? t.ink : t.mut)),
            ),
          ),
      ]),
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Expanded(child: Text(text, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: Tk.of(context).ink))),
          if (trailing != null) trailing!,
        ]),
      );
}

class Empty extends StatelessWidget {
  const Empty(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(vertical: 26), child: Center(child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: Tk.of(context).mut))));
}

class SmallBtn extends StatelessWidget {
  const SmallBtn(this.label, {super.key, required this.onTap, this.primary = false});
  final String label;
  final VoidCallback onTap;
  final bool primary;
  @override
  Widget build(BuildContext context) {
    final st = primary ? FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 14)) : OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 14));
    return primary ? FilledButton(onPressed: onTap, style: st, child: Text(label, style: const TextStyle(fontSize: 13))) : OutlinedButton(onPressed: onTap, style: st, child: Text(label, style: const TextStyle(fontSize: 13)));
  }
}

class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = Tk.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        iconTheme: IconThemeData(color: t.ink),
        title: Text(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: t.ink)),
      ),
      body: child,
    );
  }
}

void openSub(BuildContext context, String title, Widget page) {
  Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SubPage(title: title, child: page)));
}

Future<String?> pickDate(BuildContext context, String? current) async {
  final init = DateTime.tryParse(current ?? '') ?? DateTime.now();
  final r = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(2100));
  return r == null ? null : ymd(r);
}

String longDate(String d) => d.isEmpty ? 'No date' : '${dfmt(d)} ${d.substring(0, 4)}';

/// A form in a bottom sheet. [fields] may call the StateSetter to refresh. [onSave] returns true to close the sheet.
Future<void> formSheet(
  BuildContext context, {
  required String title,
  required List<Widget> Function(BuildContext, StateSetter) fields,
  required Future<bool> Function(BuildContext) onSave,
  Future<void> Function()? onDelete,
  String saveLabel = 'Save',
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Tk.of(context).card,
    shape: sheetShape,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final t = Tk.of(ctx);
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: t.ink)),
              const SizedBox(height: 14),
              ...fields(ctx, setS),
              const SizedBox(height: 20),
              Row(children: [
                if (onDelete != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: OutlinedButton(
                      onPressed: () async {
                        if (await confirmDialog(ctx, 'Delete this item?', 'This cannot be undone.')) {
                          if (ctx.mounted) Navigator.pop(ctx);
                          await onDelete();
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
                      if (await onSave(ctx) && ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(saveLabel),
                  ),
                ),
              ]),
            ]),
          ),
        ),
      );
    }),
  );
}


/// "Confirm the price you paid": used for planned payments and shopping items.
Future<void> buySheet(
  BuildContext context,
  Store s, {
  required String title,
  required double amt,
  required String cat,
  required String sub,
  required String acc,
  required Future<void> Function(double paid, String acc, String cat, String sub, String date) onDone,
}) async {
  if (!await needAccount(context, s)) return;
  if (!context.mounted) return;
  var a = s.accounts.any((x) => x.id == acc) ? acc : s.accounts.first.id;
  var c = s.expCats.any((x) => x.name == cat) ? cat : s.expCats.first.name;
  var sb = sub;
  var date = ymd(DateTime.now());
  final amtC = TextEditingController(text: amt > 0 ? fmtNum(amt) : '');
  await formSheet(
    context,
    title: title,
    saveLabel: 'Add to expenses',
    fields: (ctx, setS) => [
      Field(label: 'Price paid (${s.cur})', controller: amtC, keyboard: const TextInputType.numberWithOptions(decimal: true), big: true),
      gap12,
      SelectField(label: 'Paid from account', value: s.accName(a), onTap: () async {
        final r = await pickOne(ctx, 'Account', [for (final x in s.accounts) MapEntry(x.id, x.name)], current: a);
        if (r != null) setS(() => a = r);
      }),
      gap12,
      SelectField(label: 'Category', value: c, onTap: () async {
        final r = await pickOne(ctx, 'Category', [for (final x in s.expCats) MapEntry(x.name, x.name)], current: c);
        if (r != null) setS(() { c = r; sb = ''; });
      }),
      if (s.subsOf(c).isNotEmpty) ...[
        gap12,
        SelectField(label: 'Subcategory', value: sb.isEmpty ? 'No subcategory' : sb, onTap: () async {
          final r = await pickOne(ctx, 'Subcategory', [const MapEntry('', 'No subcategory'), for (final x in s.subsOf(c)) MapEntry(x, x)], current: sb);
          if (r != null) setS(() => sb = r);
        }),
      ],
      gap12,
      SelectField(label: 'Date', value: longDate(date), onTap: () async {
        final r = await pickDate(ctx, date);
        if (r != null) setS(() => date = r);
      }),
    ],
    onSave: (ctx) async {
      final v = parseAmount(amtC.text);
      if (v == null || v <= 0) {
        snack(ctx, 'Enter the price you paid.');
        return false;
      }
      await onDone(v, a, c, sb, date);
      return true;
    },
  );
  amtC.dispose();
}
