// Local accounts: username + password, kept only on this phone (like the first web version). Pure Dart.
import 'dart:convert';
import 'dart:math';
import 'store.dart';
import 'model.dart' show uid;
import 'sha256.dart';

/// Where accounts are saved (SharedPreferences in the app, a map in tests).
abstract class KV {
  String? get(String k);
  Future<void> set(String k, String v);
  Future<void> remove(String k);
}

class MemoryKV implements KV {
  final Map<String, String> m = {};
  @override
  String? get(String k) => m[k];
  @override
  Future<void> set(String k, String v) async => m[k] = v;
  @override
  Future<void> remove(String k) async => m.remove(k);
}

/// The app's data, saved under the key of whoever is logged in (null: nobody, nothing is read or written).
class KeyedPersist implements Persist {
  KeyedPersist(this.kv);
  final KV kv;
  String? key;
  @override
  Future<String?> read() async => key == null ? null : kv.get(key!);
  @override
  Future<void> write(String s) async {
    if (key != null) await kv.set(key!, s);
  }
}

class AuthError implements Exception {
  AuthError(this.message);
  final String message;
  @override
  String toString() => message;
}

class LocalUser {
  LocalUser({required this.id, required this.name, required this.salt, required this.hash, required this.created});
  final String id;
  String name;
  String salt;
  String hash;
  final String created;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'salt': salt, 'hash': hash, 'created': created};
  static LocalUser? from(dynamic j) {
    if (j is! Map || j['id'] is! String || j['name'] is! String || j['salt'] is! String || j['hash'] is! String) return null;
    return LocalUser(id: j['id'] as String, name: j['name'] as String, salt: j['salt'] as String, hash: j['hash'] as String, created: '${j['created'] ?? ''}');
  }
}

class Accounts {
  Accounts(this.kv, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final KV kv;
  final DateTime Function() _now;

  static const _kUsers = 'pesa_users', _kSession = 'pesa_session', legacyKey = 'pesa_state';
  List<LocalUser> users = [];
  String? sessionId;
  final List<void Function()> _ls = [];
  void addListener(void Function() f) => _ls.add(f);
  void removeListener(void Function() f) => _ls.remove(f);
  void _notify() {
    for (final f in List.of(_ls)) {
      f();
    }
  }

  final Map<String, int> _fails = {};
  final Map<String, DateTime> _lockedUntil = {};

  String stateKeyFor(String id) => 'pesa_state_$id';

  void load() {
    users = [];
    try {
      final raw = kv.get(_kUsers);
      if (raw != null && raw.isNotEmpty) {
        users = _decode(raw);
      }
    } catch (_) {}
    sessionId = kv.get(_kSession);
    if (sessionId != null && !users.any((u) => u.id == sessionId)) sessionId = null;
  }

  List<LocalUser> _decode(String raw) {
    final out = <LocalUser>[];
    final l = (jsonDecode(raw) as List);
    for (final e in l) {
      final u = LocalUser.from(e);
      if (u != null) out.add(u);
    }
    return out;
  }

  LocalUser? get current {
    for (final u in users) {
      if (u.id == sessionId) return u;
    }
    return null;
  }

  Future<void> _save() async => kv.set(_kUsers, jsonEncode(users.map((u) => u.toJson()).toList()));

  // ---------- rules ----------
  static String? checkName(String n) {
    final t = n.trim();
    if (t.length < 3) return 'Username needs at least 3 characters.';
    if (t.length > 24) return 'Username can have at most 24 characters.';
    if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(t)) return 'Use letters, numbers, dot, dash or underscore only.';
    return null;
  }

  static String? checkPassword(String p) {
    if (p.length < 6) return 'Password needs at least 6 characters.';
    if (p.length > 64) return 'Password can have at most 64 characters.';
    return null;
  }

  static String _salt() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// Salted and stretched, so the saved value cannot be turned back into the password quickly.
  static String hashPassword(String salt, String pass) {
    var h = sha256Hex('$salt:$pass');
    for (var i = 0; i < 3000; i++) {
      h = sha256Hex('$h$salt$pass');
    }
    return h;
  }

  static bool _same(String a, String b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return d == 0;
  }

  LocalUser? _find(String name) {
    final n = name.trim().toLowerCase();
    for (final u in users) {
      if (u.name.toLowerCase() == n) return u;
    }
    return null;
  }

  // ---------- actions ----------
  /// Creates the account and logs in. The first account adopts data that was on this phone before accounts existed.
  Future<LocalUser> register(String name, String pass) async {
    final e = checkName(name) ?? checkPassword(pass);
    if (e != null) throw AuthError(e);
    if (_find(name) != null) throw AuthError('That username is already taken.');
    final salt = _salt();
    final u = LocalUser(id: uid(), name: name.trim(), salt: salt, hash: hashPassword(salt, pass), created: _now().toIso8601String());
    if (users.isEmpty) {
      final old = kv.get(legacyKey);
      if (old != null && old.isNotEmpty) {
        await kv.set(stateKeyFor(u.id), old);
        await kv.remove(legacyKey);
      }
    }
    users.add(u);
    await _save();
    sessionId = u.id;
    await kv.set(_kSession, u.id);
    _notify();
    return u;
  }

  Future<LocalUser> login(String name, String pass) async {
    final key = name.trim().toLowerCase();
    final until = _lockedUntil[key];
    if (until != null && _now().isBefore(until)) {
      throw AuthError('Too many wrong attempts. Try again in ${until.difference(_now()).inSeconds + 1} seconds.');
    }
    final u = _find(name);
    final ok = u != null && _same(hashPassword(u.salt, pass), u.hash);
    if (!ok) {
      final n = (_fails[key] ?? 0) + 1;
      _fails[key] = n;
      if (n >= 5) {
        _fails[key] = 0;
        _lockedUntil[key] = _now().add(const Duration(seconds: 30));
      }
      throw AuthError('Wrong username or password.');
    }
    _fails.remove(key);
    sessionId = u.id;
    await kv.set(_kSession, u.id);
    _notify();
    return u;
  }

  Future<void> logout() async {
    sessionId = null;
    await kv.remove(_kSession);
    _notify();
  }

  Future<void> changePassword(String id, String oldPass, String newPass) async {
    final u = users.firstWhere((x) => x.id == id, orElse: () => throw AuthError('Account not found.'));
    if (!_same(hashPassword(u.salt, oldPass), u.hash)) throw AuthError('The current password is wrong.');
    final e = checkPassword(newPass);
    if (e != null) throw AuthError(e);
    u.salt = _salt();
    u.hash = hashPassword(u.salt, newPass);
    await _save();
  }

  /// Removes the account and all its data from this phone.
  Future<void> deleteAccount(String id) async {
    users.removeWhere((u) => u.id == id);
    await _save();
    await kv.remove(stateKeyFor(id));
    if (sessionId == id) await logout();
  }
}
