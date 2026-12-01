import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'api.dart';
import 'prefs.dart';
import 'session.dart';
import 'theme.dart';
import 'screens/login.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPrefs.init();
  runApp(const GsmApp());
}

class GsmApp extends StatelessWidget {
  const GsmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: AppPrefs.themeNotifier,
      builder: (ctx, mode, _) => MaterialApp(
        title: 'GSMARB ERP',
        debugShowCheckedModeBanner: false,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: mode,
        home: const AuthGate(),
      ),
    );
  }
}

/// Routes to the shell when a session cookie exists, else to login.
/// Also refreshes permissions from me_get on start.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool _checking = true;
  bool _loggedIn = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final s = await SessionManager.load();
    if (s.cookie.isEmpty) {
      if (mounted) {
        setState(() {
          _checking = false;
          _loggedIn = false;
        });
      }
      return;
    }
    await PermsStore.refresh(s);
    // Best-effort permission refresh; failure keeps the cached perms.
    try {
      final meRaw = await GsmApi.get('me_get');
      final me = (meRaw['data'] is Map<String, dynamic>)
          ? meRaw['data'] as Map<String, dynamic>
          : meRaw;
      final user = (me['user'] ?? {}) as Map<String, dynamic>;
      final raw = me['perms'] ?? me['permissions'] ?? user['perms'];
      if (raw is List) {
        final perms = raw.map((e) => e.toString()).toList();
        await SessionManager.savePerms(perms);
        await SessionManager.saveUser(
          (user['username'] ?? s.username).toString(),
          (user['shop_name'] ?? s.shop).toString(),
          (user['role'] ?? s.role).toString(),
        );
        await PermsStore.refresh(await SessionManager.load());
      }
    } catch (_) {}
    // Enter the shell only if a session actually survived the refresh
    // (a 401 above may have wiped it when no re-login was possible).
    final stillIn = (await SessionManager.load()).cookie.isNotEmpty;
    if (mounted) {
      setState(() {
        _checking = false;
        _loggedIn = stillIn;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(body: LoadingView());
    }
    return _loggedIn ? const ShellScreen() : const LoginScreen();
  }
}
