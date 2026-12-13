// Typing amounts with thousands commas (1,234,567.50). Pure Dart so it can be tested without Flutter.

/// Result of formatting what the person typed: the text and where the cursor should be.
class MoneyEdit {
  const MoneyEdit(this.text, this.cursor);
  final String text;
  final int cursor;
}

/// Keeps digits and one decimal point, groups the whole part in threes. [cursor] is the cursor position in [raw];
/// the returned cursor stays next to the same digit. Commas typed by the person are ignored (the keyboard's "."
/// is the decimal point).
MoneyEdit formatMoney(String raw, int cursor, {bool signed = false, int maxDecimals = 2}) {
  if (cursor < 0 || cursor > raw.length) cursor = raw.length;
  final neg = signed && raw.trimLeft().startsWith('-');
  var sig = 0; // digits and '.' that stand before the cursor
  final ib = StringBuffer(), fb = StringBuffer();
  var dot = false;
  for (var i = 0; i < raw.length; i++) {
    final ch = raw[i];
    final isDigit = ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57;
    if (isDigit) {
      if (dot) {
        if (fb.length >= maxDecimals) continue;
        fb.write(ch);
      } else {
        ib.write(ch);
      }
      if (i < cursor) sig++;
    } else if (ch == '.' && !dot && maxDecimals > 0) {
      dot = true;
      if (i < cursor) sig++;
    }
  }
  var whole = ib.toString().replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (whole.isEmpty && dot) whole = '0';
  final g = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) g.write(',');
    g.write(whole[i]);
  }
  final text = '${neg ? '-' : ''}$g${dot ? '.${fb.toString()}' : ''}';
  // put the cursor after the same number of digits/dots
  var pos = neg ? 1 : 0, seen = 0;
  while (pos < text.length && seen < sig) {
    if (text[pos] != ',') seen++;
    pos++;
  }
  return MoneyEdit(text, pos.clamp(0, text.length));
}

/// Adds commas to a number that is already in a field (for example when editing a record).
String groupDigits(String raw, {bool signed = true}) => formatMoney(raw.replaceFirst(RegExp(r'\.0+$'), ''), raw.length, signed: signed).text;

/// The number behind what is typed: commas and spaces are only grouping.
double? parseAmount(String s) {
  final t = s.replaceAll(',', '').replaceAll(' ', '').trim();
  if (t.isEmpty || t == '-' || t == '.') return null;
  return double.tryParse(t);
}
