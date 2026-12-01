import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted login state: the GSM_SESSID cookie, the rotating CSRF token
/// the API returns as `_token`, and who is signed in.
class SessionData {
  bool permsKnown = false;
  String cookie = '';
  String csrf = '';
  String username = '';
  String shop = '';
  String role = '';
  List<String> perms = const [];
}

class SessionManager {
  static const _kCookie = 'cookie';
  static const _kCsrf = 'csrf';
  static const _kUser = 'username';
  static const _kShop = 'shop';
  static const _kRole = 'role';
  static const _kPerms = 'perms';

  static Future<SessionData> load() async {
    final p = await SharedPreferences.getInstance();
    return SessionData()
      ..cookie = p.getString(_kCookie) ?? ''
      ..csrf = p.getString(_kCsrf) ?? ''
      ..username = p.getString(_kUser) ?? ''
      ..role = p.getString(_kRole) ?? ''
      ..shop = p.getString(_kShop) ?? ''
      ..permsKnown = p.containsKey(_kPerms)
      ..perms = p.getStringList(_kPerms) ?? const [];
  }

  static Future<bool> isLoggedIn() async =>
      (await load()).cookie.isNotEmpty;

  static Future<void> saveCookie(String cookie) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kCookie, cookie);
  }

  static Future<void> saveCsrf(String csrf) async {
    if (csrf.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    await p.setString(_kCsrf, csrf);
  }

  static Future<void> saveUser(String username, String shop,
      [String role = '']) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kUser, username);
    await p.setString(_kShop, shop);
    if (role.isNotEmpty) await p.setString(_kRole, role);
  }

  static Future<void> savePerms(List<String> perms) async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList(_kPerms, perms);
  }

  static Future<void> clear() async {
    final p = await SharedPreferences.getInstance();
    // Remove ONLY the session keys: wiping the whole store would also
    // erase AppPrefs (theme, printer, paper size) on every 401/logout.
    await p.remove(_kCookie);
    await p.remove(_kCsrf);
    await p.remove(_kUser);
    await p.remove(_kShop);
    await p.remove(_kRole);
    await p.remove(_kPerms);
    PermsStore.current.value = Perms.unknown();
  }
}

/// Mirrors the server's has_permission(): admins see everything; otherwise
/// the granted key, its bare module, or any key under the module grants
/// access. `known == false` means permissions were never fetched.
class Perms {
  final bool isAdmin;
  final List<String> granted;
  final bool known;
  const Perms(
      {required this.isAdmin, required this.granted, required this.known});

  factory Perms.unknown() =>
      const Perms(isAdmin: false, granted: [], known: false);

  bool can(String module) {
    if (isAdmin || !known) return true;
    if (granted.contains(module)) return true;
    return granted.any((p) => p == module || p.startsWith('${module}_'));
  }

  bool canAdd(String module) {
    if (isAdmin || !known) return true;
    return granted.contains(module) || granted.contains('${module}_add');
  }
}

class PermsStore {
  static final current = ValueNotifier<Perms>(Perms.unknown());

  static Future<void> refresh(SessionData s) async {
    final isAdmin = s.role == 'admin' || s.role == 'super_admin';
    current.value =
        Perms(isAdmin: isAdmin, granted: s.perms, known: s.permsKnown || isAdmin);
  }
}

/// Login credentials kept in the platform secure storage (Android
/// Keystore / iOS Keychain) when the user ticks "remember me" on the
/// login screen. Used to prefill the form and to silently re-login
/// when the server session expires, so the app stays signed in.
class SavedCredentials {
  static const _storage = FlutterSecureStorage();
  static const _kUser = 'cred_username';
  static const _kPass = 'cred_password';

  static Future<(String, String)?> load() async {
    try {
      final u = await _storage.read(key: _kUser);
      final p = await _storage.read(key: _kPass);
      if (u == null || u.isEmpty || p == null || p.isEmpty) return null;
      return (u, p);
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String username, String password) async {
    try {
      await _storage.write(key: _kUser, value: username);
      await _storage.write(key: _kPass, value: password);
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await _storage.delete(key: _kUser);
      await _storage.delete(key: _kPass);
    } catch (_) {}
  }
}
