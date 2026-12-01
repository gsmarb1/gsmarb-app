import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'session.dart';

class ApiException implements Exception {
  final String message;
  final int code;
  ApiException(this.code, String? message)
      : message =
            (message == null || message.isEmpty) ? 'خطأ $code' : message;
  @override
  String toString() => message;
}

/// JSON API client for https://gsmarb.com/api.php — GSM_SESSID cookie +
/// CSRF token (sent as `_token` in the body and as a header), Arabic
/// server errors surfaced verbatim.
class GsmApi {
  static const base = 'https://gsmarb.com/api.php';
  static const ua = 'GsmarbApp/3.0.6';

  static Future<Map<String, dynamic>> get(String action,
      [Map<String, String> params = const {}]) async {
    var res = await _getOnce(action, params);
    if (res.statusCode == 401 && await _trySilentRelogin()) {
      res = await _getOnce(action, params);
    }
    return _handle(res);
  }

  static Future<http.Response> _getOnce(String action,
      [Map<String, String> params = const {}]) async {
    final q = Map<String, String>.from(params)
      ..['action'] = action
      ..['_t'] = DateTime.now().millisecondsSinceEpoch.toString();
    final uri = Uri.parse('$base?${Uri(queryParameters: q).query}');
    final s = await SessionManager.load();
    try {
      return await http
          .get(uri, headers: _headers(s))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiException(-1, 'خطأ في الاتصال. تحقق من الإنترنت');
    }
  }

  static Future<Map<String, dynamic>> post(String action,
      Map<String, String> query, Map<String, dynamic> body) async {
    var res = await _postOnce(action, query, body);
    if (res.statusCode == 401 && action != 'login' && await _trySilentRelogin()) {
      res = await _postOnce(action, query, body);
    }
    return _handle(res);
  }

  static Future<http.Response> _postOnce(String action,
      Map<String, String> query, Map<String, dynamic> body) async {
    final q = Map<String, String>.from(query)
      ..['_t'] = DateTime.now().millisecondsSinceEpoch.toString();
    final uri =
        Uri.parse('$base?action=$action&${Uri(queryParameters: q).query}');
    final s = await SessionManager.load();
    final b = Map<String, dynamic>.from(body);
    if (s.csrf.isNotEmpty && !b.containsKey('_token')) b['_token'] = s.csrf;
    final headers = _headers(s);
    headers['Content-Type'] = 'application/json';
    if (s.csrf.isNotEmpty) headers['X-CSRF-Token'] = s.csrf;
    http.Response res;
    try {
      res = await http
          .post(uri, headers: headers, body: jsonEncode(b))
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiException(-1, 'خطأ في الاتصال. تحقق من الإنترنت');
    }
    return res;
  }

  /// Downloads an API file endpoint (e.g. invoice_pdf) to a temp file and
  /// returns it. Throws ApiException on failure.
  static Future<File> download(String action, Map<String, String> params,
      String filename) async {
    final q = Map<String, String>.from(params)..['action'] = action;
    final uri = Uri.parse('$base?${Uri(queryParameters: q).query}');
    var s = await SessionManager.load();
    http.Response res;
    try {
      res = await http
          .get(uri, headers: _headers(s))
          .timeout(const Duration(seconds: 60));
    } catch (_) {
      throw ApiException(-1, 'خطأ في الاتصال. تحقق من الإنترنت');
    }
    if (res.statusCode == 401 && await _trySilentRelogin()) {
      s = await SessionManager.load();
      try {
        res = await http
            .get(uri, headers: _headers(s))
            .timeout(const Duration(seconds: 60));
      } catch (_) {
        throw ApiException(-1, 'خطأ في الاتصال. تحقق من الإنترنت');
      }
    }
    await _persistSession(res);
    if (res.statusCode != 200 || res.bodyBytes.isEmpty) {
      throw ApiException(res.statusCode, 'تعذر تنزيل الملف');
    }
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$filename');
    await f.writeAsBytes(res.bodyBytes);
    return f;
  }

  static Future<Uint8List> downloadBytes(
      String action, Map<String, String> params) async {
    final f = await download(action, params,
        'dl-${DateTime.now().millisecondsSinceEpoch}.bin');
    return f.readAsBytes();
  }

  static Map<String, String> _headers(SessionData s) {
    final h = <String, String>{'Accept': 'application/json', 'User-Agent': ua};
    if (s.cookie.isNotEmpty) h['Cookie'] = s.cookie;
    return h;
  }

  static String? _cookieFrom(Map<String, String> headers) {
    final raw = headers['set-cookie'];
    if (raw == null) return null;
    for (final part in raw.split(',')) {
      final ck = part.split(';').first.trim();
      if (ck.startsWith('GSM_SESSID=')) return ck;
    }
    return null;
  }

  static Future<void> _persistSession(http.Response res) async {
    final ck = _cookieFrom(res.headers);
    if (ck != null && ck.isNotEmpty) await SessionManager.saveCookie(ck);
  }

  static Future<bool>? _reloginFuture;

  /// When the server session expired (401) and the user saved their
  /// credentials ("remember me"), sign in again transparently so the
  /// app stays logged in. Returns false when there are no saved
  /// credentials or the server demands more (e.g. an OTP code).
  static Future<bool> _trySilentRelogin() {
    // Concurrent 401s (the dashboard fires several requests at once)
    // must share ONE re-login instead of racing it: late callers await
    // the same future rather than failing into _handle's session wipe
    // while the re-login is still in flight.
    return _reloginFuture ??=
        _doSilentRelogin().whenComplete(() => _reloginFuture = null);
  }

  static Future<bool> _doSilentRelogin() async {
    final creds = await SavedCredentials.load();
    if (creds == null) return false;
    try {
      final res = await http
          .post(
            Uri.parse('$base?action=login'),
            headers: {
              'Accept': 'application/json',
              'User-Agent': ua,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(
                {'username': creds.$1, 'password': creds.$2}),
          )
          .timeout(const Duration(seconds: 30));
      await _persistSession(res);
      if (res.statusCode != 200) return false;
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['ok'] != true) return false;
      final token = json['_token'] ?? json['csrf_token'];
      if (token is String && token.isNotEmpty) {
        await SessionManager.saveCsrf(token);
      }
      final user = json['user'];
      if (user is Map) {
        await SessionManager.saveUser(
          (user['username'] ?? creds.$1).toString(),
          (user['shop_name'] ?? '').toString(),
          (user['role'] ?? '').toString(),
        );
        final raw = json['perms'] ?? json['permissions'] ?? user['perms'];
        if (raw is List) {
          await SessionManager.savePerms(
              raw.map((e) => e.toString()).toList());
        }
        await PermsStore.refresh(await SessionManager.load());
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>> _handle(http.Response res) async {
    await _persistSession(res);
    final code = res.statusCode;
    if (code == 401) {
      await SessionManager.clear();
      throw ApiException(401, 'انتهت الجلسة. سجل الدخول مجددًا');
    }
    Map<String, dynamic> json;
    try {
      json = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw ApiException(code, 'خطأ في استجابة الخادم ($code)');
    }
    final token = json['_token'] ?? json['csrf_token'];
    if (token is String && token.isNotEmpty) {
      await SessionManager.saveCsrf(token);
    }
    if (code == 429) {
      throw ApiException(429, (json['error'] ?? 'محاولات كثيرة جدًا').toString());
    }
    if (code == 403) {
      throw ApiException(403, (json['error'] ?? 'غير مصرح').toString());
    }
    if (json['ok'] != true) {
      throw ApiException(code, (json['error'] ?? 'خطأ غير معروف').toString());
    }
    return json;
  }
}
