import '../lib/money.dart';

int pass = 0, fail = 0;
void eq(Object? a, Object? b, String n) {
  if (a == b) {
    pass++;
  } else {
    fail++;
    print('FAIL $n: got <$a> expected <$b>');
  }
}

String type(String before, int at, String ins, {bool signed = false}) {
  final raw = before.substring(0, at) + ins + before.substring(at);
  final r = formatMoney(raw, at + ins.length, signed: signed);
  return '${r.text}|${r.cursor}';
}

void main() {
  eq(formatMoney('1234', 4).text, '1,234', 'group 4');
  eq(formatMoney('1234567', 7).text, '1,234,567', 'group 7');
  eq(formatMoney('12', 2).text, '12', 'short');
  eq(formatMoney('1,234,5', 7).text, '12,345', 'retypes groups');
  eq(formatMoney('1234.567', 8).text, '1,234.56', 'two decimals max');
  eq(formatMoney('.5', 2).text, '0.5', 'leading dot');
  eq(formatMoney('007', 3).text, '7', 'leading zeros');
  eq(formatMoney('0', 1).text, '0', 'single zero');
  eq(formatMoney('1.2.3', 5).text, '1.23', 'only one dot');
  eq(formatMoney('12a3', 4).text, '123', 'letters dropped');
  eq(formatMoney('-1500', 5, signed: true).text, '-1,500', 'negative when signed');
  eq(formatMoney('-1500', 5).text, '1,500', 'minus dropped when not signed');
  eq(formatMoney('', 0).text, '', 'empty');
  eq(formatMoney('1000.', 5).text, '1,000.', 'trailing dot kept while typing');
  // typing one digit at a time
  var t = '';
  var cur = 0;
  for (final ch in '1234567'.split('')) {
    final r = formatMoney(t.substring(0, cur) + ch + t.substring(cur), cur + 1);
    t = r.text;
    cur = r.cursor;
  }
  eq(t, '1,234,567', 'typed one by one');
  eq(cur, t.length, 'cursor at the end');
  // inserting in the middle keeps the cursor next to the same digit
  eq(type('1,234', 1, '9'), '19,234|2', 'insert after first digit');
  eq(type('1,234', 3, '9'), '12,934|4', 'insert in the middle');
  final del = formatMoney('1,34', 3); // deleted the "2" in 1,234 -> "1,34"
  eq(del.text, '134', 'delete regroups');
  eq(groupDigits('5000'), '5,000', 'groupDigits');
  eq(groupDigits('5000.0'), '5,000', 'trailing .0 dropped');
  eq(groupDigits('1234567.5'), '1,234,567.5', 'groupDigits decimal');
  eq(parseAmount('1,234,567.50'), 1234567.5, 'parse with commas');
  eq(parseAmount('2,500'), 2500.0, 'parse 2,500 is two thousand five hundred');
  eq(parseAmount('-1,000'), -1000.0, 'parse negative');
  eq(parseAmount(''), null, 'parse empty');
  eq(parseAmount('-'), null, 'parse minus only');
  print('$pass passed, $fail failed');
}
