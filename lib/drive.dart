// Google Drive API v3 client for the hidden appDataFolder. Pure Dart (dart:io only), so it can be tested without Flutter.
// Authorization (the access token) is supplied by the caller; this file never sees passwords.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum DriveErrorKind { network, auth, permission, quota, notFound, other }

class DriveError implements Exception {
  DriveError(this.kind, this.message);
  final DriveErrorKind kind;
  final String message;
  @override
  String toString() => message;
}

class DriveFile {
  const DriveFile(this.id, this.modified, this.size);
  final String id;
  final DateTime? modified;
  final int size;
}

/// [token] is asked for before every request; with `refresh: true` after the server rejected the old token.
typedef TokenProvider = Future<String> Function({bool refresh});

class DriveClient {
  DriveClient(this.token, {this.apiBase = 'https://www.googleapis.com', this.fileName = 'pesa-backup.json', this.timeout = const Duration(seconds: 40)});
  final TokenProvider token;
  final String apiBase;
  final String fileName;
  final Duration timeout;

  Future<_Resp> _send(String method, String url, {List<int>? body, String? contentType}) async {
    var refresh = false;
    for (var attempt = 0; attempt < 2; attempt++) {
      final t = await token(refresh: refresh);
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      try {
        final req = await client.openUrl(method, Uri.parse(url)).timeout(timeout);
        req.headers.set('Authorization', 'Bearer $t');
        if (body != null) {
          req.headers.set('Content-Type', contentType ?? 'application/octet-stream');
          req.contentLength = body.length;
          req.add(body);
        }
        final res = await req.close().timeout(timeout);
        final bytes = await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b)).timeout(timeout);
        if (res.statusCode == 401 && attempt == 0) {
          refresh = true; // expired token: get a fresh one and try once more
          continue;
        }
        if (res.statusCode >= 400) throw _fail(res.statusCode, utf8.decode(bytes, allowMalformed: true));
        return _Resp(res.statusCode, bytes);
      } on SocketException {
        throw DriveError(DriveErrorKind.network, 'No internet connection. Check your connection and try again.');
      } on TimeoutException {
        throw DriveError(DriveErrorKind.network, 'Google Drive took too long to answer. Try again.');
      } on HttpException {
        throw DriveError(DriveErrorKind.network, 'The connection to Google Drive was interrupted. Try again.');
      } on HandshakeException {
        throw DriveError(DriveErrorKind.network, 'A secure connection to Google could not be made.');
      } finally {
        client.close(force: true);
      }
    }
    throw DriveError(DriveErrorKind.auth, 'Google sign-in expired. Sign in again.');
  }

  DriveError _fail(int code, String body) {
    var reason = '';
    try {
      final j = jsonDecode(body);
      final e = j is Map ? j['error'] : null;
      if (e is Map && e['errors'] is List && (e['errors'] as List).isNotEmpty) reason = '${(e['errors'] as List).first['reason']}';
    } catch (_) {}
    if (code == 401) return DriveError(DriveErrorKind.auth, 'Google sign-in expired. Sign in again.');
    if (code == 403) {
      if (reason == 'storageQuotaExceeded') return DriveError(DriveErrorKind.quota, 'Your Google Drive is full. Free some space and try again.');
      if (reason == 'rateLimitExceeded' || reason == 'userRateLimitExceeded') {
        return DriveError(DriveErrorKind.other, 'Google is busy. Try again in a minute.');
      }
      return DriveError(DriveErrorKind.permission, 'Pesa does not have permission to use Google Drive. Allow access when asked, then try again.');
    }
    if (code == 404) return DriveError(DriveErrorKind.notFound, 'The backup file was not found in Google Drive.');
    if (code == 429) return DriveError(DriveErrorKind.other, 'Google is busy. Try again in a minute.');
    if (code >= 500) return DriveError(DriveErrorKind.other, 'Google Drive is having trouble right now ($code). Try again later.');
    return DriveError(DriveErrorKind.other, 'Google Drive refused the request ($code).');
  }

  /// All backup files with our name in the app folder, newest first (normally exactly one).
  Future<List<DriveFile>> list() async {
    final q = Uri.encodeQueryComponent("name='$fileName' and trashed=false");
    final r = await _send('GET', '$apiBase/drive/v3/files?spaces=appDataFolder&q=$q&fields=${Uri.encodeQueryComponent('files(id,modifiedTime,size)')}&orderBy=modifiedTime%20desc&pageSize=20');
    final files = (jsonDecode(utf8.decode(r.body)) as Map)['files'];
    final out = <DriveFile>[];
    if (files is List) {
      for (final f in files) {
        if (f is Map && f['id'] is String) {
          out.add(DriveFile(f['id'] as String, DateTime.tryParse('${f['modifiedTime']}'), int.tryParse('${f['size']}') ?? 0));
        }
      }
    }
    return out;
  }

  Future<DriveFile?> find() async {
    final l = await list();
    return l.isEmpty ? null : l.first;
  }

  Future<String> download(String id) async {
    final r = await _send('GET', '$apiBase/drive/v3/files/$id?alt=media');
    return utf8.decode(r.body);
  }

  /// Updates the existing backup, or creates it the first time. Extra copies (if any) are removed, so there is one file.
  Future<DriveFile> save(String json) async {
    final data = utf8.encode(json);
    final existing = await list();
    DriveFile keep;
    if (existing.isNotEmpty) {
      final id = existing.first.id;
      await _send('PATCH', '$apiBase/upload/drive/v3/files/$id?uploadType=media', body: data, contentType: 'application/json');
      keep = existing.first;
      for (final extra in existing.skip(1)) {
        try {
          await _send('DELETE', '$apiBase/drive/v3/files/${extra.id}');
        } on DriveError {
          // a leftover copy is harmless; the newest one is always used
        }
      }
    } else {
      final b = 'pesa${DateTime.now().microsecondsSinceEpoch}';
      final body = <int>[
        ...utf8.encode('--$b\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n{"name":"$fileName","parents":["appDataFolder"]}\r\n--$b\r\nContent-Type: application/json\r\n\r\n'),
        ...data,
        ...utf8.encode('\r\n--$b--'),
      ];
      final r = await _send('POST', '$apiBase/upload/drive/v3/files?uploadType=multipart&fields=id', body: body, contentType: 'multipart/related; boundary=$b');
      final id = (jsonDecode(utf8.decode(r.body)) as Map)['id'] as String;
      keep = DriveFile(id, DateTime.now(), data.length);
    }
    return keep;
  }
}

class _Resp {
  _Resp(this.code, this.body);
  final int code;
  final List<int> body;
}
