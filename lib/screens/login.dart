import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../api.dart';
import '../session.dart';
import '../theme.dart';
import 'shell.dart';

/// Login against the ERP's `login` action. Handles the optional OTP
/// step (the server asks for a one-time code when 2FA is enabled).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _otp = TextEditingController();
  bool _busy = false;
  bool _needOtp = false;
  bool _hidePass = true;
  bool _remember = true;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  Future<void> _prefill() async {
    final creds = await SavedCredentials.load();
    if (creds == null || !mounted) return;
    setState(() {
      _user.text = creds.$1;
      _pass.text = creds.$2;
      _remember = true;
    });
  }

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    _otp.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final u = _user.text.trim();
    final p = _pass.text;
    if (u.isEmpty || p.isEmpty) {
      snack(context, 'أدخل اسم المستخدم وكلمة المرور');
      return;
    }
    setState(() => _busy = true);
    try {
      final body = <String, dynamic>{'username': u, 'password': p};
      if (_needOtp && _otp.text.trim().isNotEmpty) {
        body['otp'] = _otp.text.trim();
      }
      final json = await GsmApi.post('login', {}, body);
      final user = (json['user'] ?? {}) as Map<String, dynamic>;
      await SessionManager.saveUser(
        (user['username'] ?? u).toString(),
        (user['shop_name'] ?? '').toString(),
        (user['role'] ?? '').toString(),
      );
      final raw = json['perms'] ?? json['permissions'] ?? user['perms'];
      if (raw is List) {
        await SessionManager.savePerms(
            raw.map((e) => e.toString()).toList());
      }
      await PermsStore.refresh(await SessionManager.load());
      if (_remember) {
        await SavedCredentials.save(u, p);
      } else {
        await SavedCredentials.clear();
      }
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const ShellScreen()),
        (_) => false,
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      // The server signals the OTP step either by flag or by message.
      if (!_needOtp &&
          (e.message.contains('OTP') ||
              e.message.contains('رمز') ||
              e.message.contains('التحقق'))) {
        setState(() => _needOtp = true);
      }
      snack(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      snack(context, 'خطأ في الاتصال');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: Demo.seed,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: const Icon(Icons.storefront_rounded,
                          size: 44, color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('GSMARB ERP',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 4),
                  Text('نظام إدارة محلات الموبايل',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Demo.muted(context))),
                  const SizedBox(height: 28),
                  AppCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _user,
                          decoration: const InputDecoration(
                            labelText: 'اسم المستخدم',
                            prefixIcon: Icon(Icons.person_rounded),
                          ),
                          textInputAction: TextInputAction.next,
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _pass,
                          obscureText: _hidePass,
                          decoration: InputDecoration(
                            labelText: 'كلمة المرور',
                            prefixIcon: const Icon(Icons.lock_rounded),
                            suffixIcon: IconButton(
                              icon: Icon(_hidePass
                                  ? Icons.visibility_rounded
                                  : Icons.visibility_off_rounded),
                              onPressed: () =>
                                  setState(() => _hidePass = !_hidePass),
                            ),
                          ),
                          textInputAction: _needOtp
                              ? TextInputAction.next
                              : TextInputAction.done,
                          onSubmitted: (_) {
                            if (!_needOtp) _login();
                          },
                        ),
                        if (_needOtp) ...[
                          const SizedBox(height: 12),
                          TextField(
                            controller: _otp,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'رمز التحقق (OTP)',
                              prefixIcon:
                                  Icon(Icons.verified_user_rounded),
                            ),
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _login(),
                          ),
                        ],
                        CheckboxListTile(
                          value: _remember,
                          onChanged: (v) =>
                              setState(() => _remember = v ?? true),
                          title: const Text('حفظ بيانات الدخول'),
                          subtitle: const Text(
                              'دخول تلقائي عند انتهاء الجلسة'),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                        ),
                        const SizedBox(height: 18),
                        FilledButton(
                          style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 52)),
                          onPressed: _busy ? null : _login,
                          child: _busy
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2))
                              : const Text('تسجيل الدخول'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FutureBuilder<PackageInfo>(
                    future: PackageInfo.fromPlatform(),
                    builder: (ctx, snap) => Text(
                        'الإصدار ${snap.data?.version ?? ''}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 12, color: Demo.muted(context))),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
