// Run with:  dart test/backup_test.dart   (needs only the Dart SDK)
import 'dart:convert';
import 'dart:io';
import '../lib/backup.dart';
import '../lib/drive.dart';
import '../lib/store.dart';

int pass = 0, fail = 0;
void ok(bool c, String name) {
  if (c) {
    pass++;
    print('PASS $name');
  } else {
    fail++;
    print('FAIL $name');
  }
}

/// A tiny stand-in for the Drive API (appDataFolder only).
class FakeDrive {
  final files = <String, Map<String, dynamic>>{}; // id -> {name, body, modified}
  int seq = 0;
  String goodToken = 'good';
  int status = 0; // when non-zero every request answers with this status
  String errBody = '';
  int calls = 0;
  late HttpServer server;
  Future<void> start() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen(_handle);
  }

  String get base => 'http://127.0.0.1:${server.port}';

  Future<void> _handle(HttpRequest r) async {
    calls++;
    final bytes = await r.fold<List<int>>(<int>[], (a, b) => a..addAll(b));
    void send(int code, Object? j, {String? text}) {
      r.response.statusCode = code;
      r.response.headers.contentType = ContentType.json;
      r.response.write(text ?? jsonEncode(j));
      r.response.close();
    }

    if (status != 0) return send(status, null, text: errBody);
    if (r.headers.value('authorization') != 'Bearer $goodToken') return send(401, {'error': {'code': 401}});
    final path = r.uri.path;
    final now = DateTime.now().toUtc().toIso8601String();
    if (r.method == 'GET' && path == '/drive/v3/files') {
      if (r.uri.queryParameters['spaces'] != 'appDataFolder') return send(400, {});
      final list = files.entries.map((e) => {'id': e.key, 'modifiedTime': e.value['modified'], 'size': '${(e.value['body'] as List).length}', 'n': e.value['name']}).toList()
        ..sort((a, b) => '${b['modifiedTime']}'.compareTo('${a['modifiedTime']}'));
      return send(200, {'files': list.map((m) => {'id': m['id'], 'modifiedTime': m['modifiedTime'], 'size': m['size']}).toList()});
    }
    if (r.method == 'GET' && path.startsWith('/drive/v3/files/')) {
      final f = files[path.split('/').last];
      if (f == null) return send(404, {'error': {'code': 404}});
      r.response.statusCode = 200;
      r.response.add(f['body'] as List<int>);
      return r.response.close();
    }
    if (r.method == 'DELETE') {
      files.remove(path.split('/').last);
      r.response.statusCode = 204;
      return r.response.close();
    }
    if (r.method == 'PATCH') {
      final f = files[path.split('/').last];
      if (f == null) return send(404, {});
      f['body'] = bytes;
      f['modified'] = now;
      return send(200, {'id': path.split('/').last});
    }
    if (r.method == 'POST' && path == '/upload/drive/v3/files') {
      final txt = utf8.decode(bytes);
      final parts = txt.split(RegExp(r'--pesa\d+'));
      final meta = jsonDecode(parts[1].split('\r\n\r\n')[1].trim()) as Map;
      if ((meta['parents'] as List).first != 'appDataFolder') return send(400, {});
      var content = parts[2].split('\r\n\r\n').sublist(1).join('\r\n\r\n');
      content = content.substring(0, content.length - 2);
      final id = 'f${++seq}';
      files[id] = {'name': meta['name'], 'body': utf8.encode(content), 'modified': now};
      return send(200, {'id': id});
    }
    send(400, {});
  }
}

Store sample() {
  final s = Store(MemoryPersist());
  final j = jsonDecode(File('test/web_sample.json').readAsStringSync()) as Map;
  s.importSync(Map<String, dynamic>.from((j['backup'] as Map)['data'] as Map));
  return s;
}

Future<void> main() async {
  final s = sample();
  final fd = FakeDrive();
  await fd.start();
  String tok = 'good';
  var refreshed = 0;
  final drive = DriveClient(({bool refresh = false}) async {
    if (refresh) refreshed++;
    return refresh ? fd.goodToken : tok;
  }, apiBase: fd.base);

  // ----- the backup file
  final raw = buildBackup(s, owner: 'baraka@example.com');
  final m = jsonDecode(raw) as Map;
  ok(m['app'] == 'pesa' && m['v'] == 1, 'envelope keeps app/v so the web app can read it');
  ok((m['backup'] as Map)['version'] == kBackupVersion && (m['backup'] as Map)['appVersion'] == kAppVersion, 'backup version and app version are written');
  ok(DateTime.tryParse((m['backup'] as Map)['created'] as String) != null, 'creation date is written');
  final data = m['data'] as Map;
  final keys = s.toJson().keys.toSet();
  ok(keys.every(data.containsKey), 'every Store field is in the backup (${keys.length} keys)');
  for (final k in ['accounts', 'tx', 'cats', 'subs', 'profile', 'goals', 'debts', 'plans', 'lists', 'budgets', 'notif', 'cur']) {
    ok(data.containsKey(k), 'data has "$k"');
  }
  ok(jsonEncode(data) == jsonEncode(s.toJson()), 'data is identical to the local database');
  final withSecret = sample()..extra['token'] = 'abc'..extra['pin'] = '1234'..extra['nested'] = {'password': 'x', 'keep': 1};
  final rs = buildBackup(withSecret);
  ok(!rs.contains('abc') && !rs.contains('1234') && !rs.contains('"password"') && rs.contains('"keep"'), 'secrets are removed, normal data stays');

  // ----- Drive: first backup creates the file, later ones update it
  ok(await drive.find() == null, 'no backup yet -> find() is null');
  final f1 = await drive.save(raw);
  ok(fd.files.length == 1 && fd.files[f1.id]!['name'] == 'pesa-backup.json', 'first backup creates one file in appDataFolder');
  final s2 = sample()..cur = 'USD';
  await drive.save(buildBackup(s2, owner: 'baraka@example.com'));
  ok(fd.files.length == 1, 'second backup updates the same file (no duplicate)');
  final back = await drive.download((await drive.find())!.id);
  ok(inspectBackup(back, expectOwner: 'BARAKA@example.com').records == s.tx.length, 'download + inspect works (owner compared ignoring case)');
  // duplicates left by something else are cleaned
  fd.files['dup'] = {'name': 'pesa-backup.json', 'body': utf8.encode(raw), 'modified': '2000-01-01T00:00:00Z'};
  await drive.save(raw);
  ok(fd.files.length == 1, 'duplicate copies are removed on the next backup');

  // ----- tokens
  tok = 'expired';
  refreshed = 0;
  ok((await drive.find()) != null && refreshed == 1, 'expired token is refreshed once and the request succeeds');
  fd.goodToken = 'other';
  tok = 'bad';
  try {
    await DriveClient(({bool refresh = false}) async => 'still-bad', apiBase: fd.base).find();
    ok(false, 'a token that stays invalid fails');
  } on DriveError catch (e) {
    ok(e.kind == DriveErrorKind.auth, 'token that stays invalid -> auth error');
  }
  fd.goodToken = 'good';

  // ----- errors
  Future<DriveErrorKind?> kind(int code, String body) async {
    fd.status = code;
    fd.errBody = body;
    try {
      await drive.save(raw);
      return null;
    } on DriveError catch (e) {
      return e.kind;
    } finally {
      fd.status = 0;
    }
  }

  ok(await kind(403, '{"error":{"errors":[{"reason":"insufficientPermissions"}]}}') == DriveErrorKind.permission, '403 insufficient permissions -> permission error');
  ok(await kind(403, '{"error":{"errors":[{"reason":"storageQuotaExceeded"}]}}') == DriveErrorKind.quota, '403 quota -> quota error');
  ok(await kind(500, '') == DriveErrorKind.other, '500 -> readable error');
  fd.files.clear();
  try {
    await drive.download('nope');
    ok(false, 'missing file fails');
  } on DriveError catch (e) {
    ok(e.kind == DriveErrorKind.notFound, 'missing file -> notFound');
  }
  ok(await drive.find() == null, 'missing backup -> find() null (screen says "no backup yet")');
  final dead = DriveClient(({bool refresh = false}) async => 'good', apiBase: 'http://127.0.0.1:1');
  try {
    await dead.find();
    ok(false, 'no network fails');
  } on DriveError catch (e) {
    ok(e.kind == DriveErrorKind.network && e.message.contains('internet'), 'no network -> friendly network error');
  }

  // ----- restore safety
  final local = sample();
  final before = jsonEncode(local.toJson());
  Future<String?> tryRestore(String text, {String? owner}) async {
    try {
      await restoreBackup(local, text, expectOwner: owner);
      return null;
    } on BackupException catch (e) {
      return e.message;
    }
  }

  ok(await tryRestore('not json at all') != null && jsonEncode(local.toJson()) == before, 'garbage file rejected, local data unchanged');
  ok(await tryRestore('{"app":"other","data":{}}') != null && jsonEncode(local.toJson()) == before, 'foreign file rejected, local data unchanged');
  ok(await tryRestore('{"app":"pesa","data":{"tx":"x"}}') != null && jsonEncode(local.toJson()) == before, 'tx not a list -> rejected, data unchanged');
  ok(await tryRestore('{"app":"pesa","data":{"tx":[],"budgets":[1]}}') != null && jsonEncode(local.toJson()) == before, 'wrong shape -> rejected, data unchanged');
  final newer = jsonDecode(raw) as Map..['backup'] = {'version': 99};
  ok((await tryRestore(jsonEncode(newer)))!.contains('newer') && jsonEncode(local.toJson()) == before, 'backup from a newer app -> rejected, data unchanged');
  final other = await tryRestore(raw, owner: 'someone.else@example.com');
  ok(other != null && other.contains('baraka@example.com') && jsonEncode(local.toJson()) == before, 'backup of another Google account -> rejected, data unchanged');

  final target = Store(MemoryPersist());
  await target.load();
  String? safety;
  final info = await restoreBackup(target, raw, expectOwner: 'baraka@example.com', saveSafetyCopy: (c) async => safety = c);
  ok(jsonEncode(target.toJson()) == jsonEncode(s.toJson()), 'valid backup restores everything exactly');
  ok(info.records == s.tx.length && info.appVersion == kAppVersion && info.created != null, 'restore reports date, app version and counts');
  ok(safety == null, 'no safety copy needed when the phone was empty');
  final over = sample()..cur = 'EUR';
  await restoreBackup(over, raw, saveSafetyCopy: (c) async => safety = c);
  ok(safety != null && inspectBackup(safety!).records == s.tx.length && over.cur == s.cur, 'existing data is saved as a safety copy before it is replaced');
  // a plain web-app backup (no envelope) is still accepted by the old importer; inspect needs the envelope app/data
  final web = jsonEncode((jsonDecode(File('test/web_sample.json').readAsStringSync()) as Map)['backup']);
  ok(inspectBackup(web).records == s.tx.length, 'the web app backup file is accepted');

  await fd.server.close(force: true);
  print('\n$pass passed, $fail failed');
  exit(fail == 0 ? 0 : 1);
}
