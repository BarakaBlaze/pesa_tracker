// The backup file: what goes in, how it is checked, and how it is restored. Pure Dart (testable without Flutter).
import 'dart:convert';
import 'store.dart';

/// Keep in step with `version:` in pubspec.yaml.
const String kAppVersion = '2.3.0';

/// Version of the backup envelope written by this app. Older apps and the web app read the same file
/// (they only need `app`, `v` and `data`).
const int kBackupVersion = 2;

/// Keys that must never leave the phone, even if they ever end up in the data.
const _secretKeys = {'pin', 'pass', 'password', 'passwd', 'token', 'accessToken', 'idToken', 'refreshToken', 'lockHash', 'lock_hash', 'salt', 'secret'};

class BackupException implements Exception {
  BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

class BackupInfo {
  BackupInfo({required this.created, required this.appVersion, required this.version, required this.owner, required this.counts, required this.attachments});
  final DateTime? created;
  final String appVersion;
  final int version;
  final String owner;
  final Map<String, int> counts;
  final int attachments;

  int get records => counts['transactions'] ?? 0;
}

Map<String, dynamic> _scrub(Map<String, dynamic> m) {
  final out = <String, dynamic>{};
  m.forEach((k, v) {
    if (_secretKeys.contains(k)) return;
    out[k] = v is Map<String, dynamic> ? _scrub(v) : v;
  });
  return out;
}

Map<String, int> countsOf(Map data) {
  int n(String k) => data[k] is List ? (data[k] as List).length : 0;
  final cats = data['cats'];
  return {
    'accounts': n('accounts'),
    'transactions': n('tx'),
    'budgets': data['budgets'] is Map ? (data['budgets'] as Map).length : 0,
    'goals': n('goals'),
    'debts': n('debts'),
    'plannedPayments': n('plans'),
    'shoppingLists': n('lists'),
    'categories': cats is Map ? ((cats['expense'] is List ? (cats['expense'] as List).length : 0) + (cats['income'] is List ? (cats['income'] as List).length : 0)) : 0,
  };
}

int attachmentCount(Map data) {
  var c = 0;
  final tx = data['tx'];
  if (tx is List) {
    for (final t in tx) {
      if (t is Map && t['att'] is List) c += (t['att'] as List).length;
    }
  }
  return c;
}

/// The complete backup as JSON text.
String buildBackup(Store s, {String owner = '', DateTime? now}) {
  final data = _scrub(s.toJson());
  final t = (now ?? DateTime.now()).toUtc();
  return const JsonEncoder.withIndent(' ').convert({
    'app': 'pesa',
    'v': 1, // lets the web app and older versions read this file too
    'backup': {
      'format': 'pesa-backup',
      'version': kBackupVersion,
      'created': t.toIso8601String(),
      'appVersion': kAppVersion,
      'platform': 'flutter',
      'owner': owner,
      'counts': countsOf(data),
      'attachments': attachmentCount(data),
    },
    'data': data,
  });
}

/// Checks a downloaded backup completely, without touching any local data. Throws [BackupException] in plain words.
BackupInfo inspectBackup(String raw, {String? expectOwner}) {
  dynamic o;
  try {
    o = jsonDecode(raw.trim());
  } catch (_) {
    throw BackupException('The backup file is damaged and could not be read.');
  }
  if (o is! Map || o['app'] != 'pesa' || o['data'] is! Map) throw BackupException('This file is not a Pesa backup.');
  final meta = o['backup'] is Map ? o['backup'] as Map : const {};
  final ver = meta['version'] is int ? meta['version'] as int : 1;
  if (ver > kBackupVersion) {
    throw BackupException('This backup was made by a newer version of Pesa. Update the app, then restore.');
  }
  final data = o['data'] as Map;
  if (data['tx'] is! List) throw BackupException('The backup has no transactions list, so it looks incomplete.');
  for (final k in ['accounts', 'goals', 'debts', 'plans', 'lists']) {
    if (data[k] != null && data[k] is! List) throw BackupException('The backup is damaged ("$k" is not a list).');
  }
  for (final k in ['budgets', 'notif', 'profile', 'cats', 'subs']) {
    if (data[k] != null && data[k] is! Map) throw BackupException('The backup is damaged ("$k" is not valid).');
  }
  final owner = '${meta['owner'] ?? ''}'.trim();
  if (expectOwner != null && expectOwner.isNotEmpty && owner.isNotEmpty && owner.toLowerCase() != expectOwner.toLowerCase()) {
    throw BackupException('This backup belongs to $owner, but you are signed in as $expectOwner.');
  }
  // Dry run: load it into a scratch store; if that fails nothing real was touched.
  try {
    final scratch = Store(MemoryPersist());
    scratch.importSync(Map<String, dynamic>.from(data));
  } catch (_) {
    throw BackupException('The backup could not be loaded, so your data was left unchanged.');
  }
  return BackupInfo(
    created: DateTime.tryParse('${meta['created'] ?? o['exported'] ?? ''}')?.toLocal(),
    appVersion: '${meta['appVersion'] ?? (o['device'] == 'flutter' ? 'unknown' : 'web app')}',
    version: ver,
    owner: owner,
    counts: countsOf(data),
    attachments: attachmentCount(data),
  );
}

/// Validates, keeps a safety copy of the current data through [saveSafetyCopy], then replaces the local data.
Future<BackupInfo> restoreBackup(Store s, String raw, {String? expectOwner, Future<void> Function(String current)? saveSafetyCopy}) async {
  final info = inspectBackup(raw, expectOwner: expectOwner); // nothing has changed yet
  if (saveSafetyCopy != null && s.tx.isNotEmpty) await saveSafetyCopy(buildBackup(s, owner: expectOwner ?? ''));
  await s.importJson(raw);
  return info;
}
