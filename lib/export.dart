// Pure Dart: CSV and a real .xlsx workbook (no packages).
import 'dart:convert';
import 'dart:typed_data';
import 'model.dart';
import 'store.dart';
import 'domain.dart';

String _q(String v) => '"${v.replaceAll('"', '""')}"';

String txCsv(Store s) {
  final rows = <List<String>>[
    ['Date', 'Type', 'Category', 'Subcategory', 'Account', 'To account', 'Amount', 'Note']
  ];
  for (final t in s.sorted(s.tx)) {
    rows.add([t.date, t.type, t.cat, t.sub, s.accName(t.acc), t.to.isEmpty ? '' : s.accName(t.to), fmtNum(t.amt), t.note]);
  }
  return '\uFEFF${rows.map((r) => r.map(_q).join(',')).join('\r\n')}';
}

class Sheet {
  final String name;
  final List<String> header;
  final List<List<Object?>> rows;
  Sheet(this.name, this.header, this.rows);
}

List<Sheet> exportSheets(Store s) => [
      Sheet('Transactions', ['Date', 'Type', 'Category', 'Subcategory', 'Account', 'To account', 'Amount', 'Note'], [
        for (final t in s.sorted(s.tx)) [t.date, t.type, t.cat, t.sub, s.accName(t.acc), t.to.isEmpty ? '' : s.accName(t.to), t.amt, t.note]
      ]),
      Sheet('Accounts', ['Account', 'Starting balance', 'Current balance'], [for (final a in s.accounts) [a.name, a.open, s.accBal(a.id)]]),
      Sheet('Budgets', ['Category', 'Monthly limit'], [for (final c in s.budgets.keys) [c, s.limitOf(c)]]),
      Sheet('Goals', ['Goal', 'Target', 'Saved', 'Target date'], [for (final g in s.goals) [g.name, g.target, g.saved, g.date]]),
      Sheet('Debts', ['Direction', 'Person', 'Amount', 'Due date', 'Status', 'Note'], [
        for (final d in s.debts) [d.dir == 'owed' ? 'Owed to me' : 'I owe', d.who, d.amt, d.due, d.done ? 'Paid' : 'Open', d.note]
      ]),
      Sheet('Planned payments', ['Name', 'Amount', 'Account', 'Next date', 'Repeats'], [
        for (final p in s.plans.where((p) => p.active)) [p.name, p.amt, s.accName(p.acc), p.date, freqLabels[p.freq] ?? p.freq]
      ]),
      Sheet('Shopping lists', ['List', 'Item', 'Expected price', 'Price paid', 'Bought'], [
        for (final l in s.lists) for (final i in l.items) [l.name, i.name, i.price, i.done ? i.paid : '', i.done ? 'Yes' : 'No']
      ]),
    ];

// ---------- zip (stored, no compression) ----------
final List<int> _crcTable = List.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

int crc32(List<int> d) {
  var c = 0xFFFFFFFF;
  for (final b in d) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

Uint8List zipStored(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  const dosDate = ((2026 - 1980) << 9) | (1 << 5) | 1;
  var n = 0;
  files.forEach((name, data) {
    final nm = utf8.encode(name), crc = crc32(data), off = out.length;
    u32(out, 0x04034b50); u16(out, 20); u16(out, 0x0800); u16(out, 0); u16(out, 0); u16(out, dosDate);
    u32(out, crc); u32(out, data.length); u32(out, data.length); u16(out, nm.length); u16(out, 0);
    out.add(nm); out.add(data);
    u32(central, 0x02014b50); u16(central, 20); u16(central, 20); u16(central, 0x0800); u16(central, 0); u16(central, 0); u16(central, dosDate);
    u32(central, crc); u32(central, data.length); u32(central, data.length); u16(central, nm.length); u16(central, 0); u16(central, 0);
    u16(central, 0); u16(central, 0); u32(central, 0); u32(central, off);
    central.add(nm);
    n++;
  });
  final cdOff = out.length, cdLen = central.length;
  out.add(central.toBytes());
  u32(out, 0x06054b50); u16(out, 0); u16(out, 0); u16(out, n); u16(out, n); u32(out, cdLen); u32(out, cdOff); u16(out, 0);
  return out.toBytes();
}

// ---------- xlsx ----------
String _x(String v) {
  final b = StringBuffer();
  for (final c in v.runes) {
    if (c < 0x20 && c != 9 && c != 10 && c != 13) continue;
    switch (c) {
      case 38: b.write('&amp;');
      case 60: b.write('&lt;');
      case 62: b.write('&gt;');
      case 34: b.write('&quot;');
      default: b.writeCharCode(c);
    }
  }
  return b.toString();
}

String _col(int i) => String.fromCharCode(65 + i);
const String _ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const String _hdr = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';

String _cell(String ref, Object? v, {bool bold = false}) {
  final s = bold ? ' s="1"' : '';
  if (v is num) return '<c r="$ref"$s><v>${v is int ? v : (v == v.roundToDouble() ? v.round() : v)}</v></c>';
  final t = v == null ? '' : '$v';
  if (t.isEmpty) return '';
  return '<c r="$ref" t="inlineStr"$s><is><t xml:space="preserve">${_x(t)}</t></is></c>';
}

String _sheetXml(Sheet sh) {
  final b = StringBuffer('$_hdr<worksheet xmlns="$_ns"><cols>');
  for (var i = 0; i < sh.header.length; i++) {
    b.write('<col min="${i + 1}" max="${i + 1}" width="${sh.header[i].length + 6 < 16 ? 16 : sh.header[i].length + 6}" customWidth="1"/>');
  }
  b.write('</cols><sheetData><row r="1">');
  for (var i = 0; i < sh.header.length; i++) {
    b.write(_cell('${_col(i)}1', sh.header[i], bold: true));
  }
  b.write('</row>');
  for (var r = 0; r < sh.rows.length; r++) {
    b.write('<row r="${r + 2}">');
    for (var i = 0; i < sh.rows[r].length; i++) {
      b.write(_cell('${_col(i)}${r + 2}', sh.rows[r][i]));
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

Uint8List xlsxBytes(List<Sheet> sheets) {
  final f = <String, List<int>>{};
  final ct = StringBuffer('$_hdr<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
  final wb = StringBuffer('$_hdr<workbook xmlns="$_ns" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  final rel = StringBuffer('$_hdr<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < sheets.length; i++) {
    final n = i + 1;
    ct.write('<Override PartName="/xl/worksheets/sheet$n.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    wb.write('<sheet name="${_x(sheets[i].name)}" sheetId="$n" r:id="rId$n"/>');
    rel.write('<Relationship Id="rId$n" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$n.xml"/>');
    f['xl/worksheets/sheet$n.xml'] = utf8.encode(_sheetXml(sheets[i]));
  }
  ct.write('</Types>');
  wb.write('</sheets></workbook>');
  rel.write('<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>');
  final files = <String, List<int>>{
    '[Content_Types].xml': utf8.encode(ct.toString()),
    '_rels/.rels': utf8.encode('$_hdr<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'),
    'xl/workbook.xml': utf8.encode(wb.toString()),
    'xl/_rels/workbook.xml.rels': utf8.encode(rel.toString()),
    'xl/styles.xml': utf8.encode('$_hdr<styleSheet xmlns="$_ns"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>'),
    ...f,
  };
  return zipStored(files);
}
