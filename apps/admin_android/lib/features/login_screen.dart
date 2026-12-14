import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth, required this.onSignedIn});
  final AdminAuthService auth;
  final VoidCallback onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController(text: 'mhamadkors2@gmail.com');
  final _password = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  bool _registerMode = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'أدخل البريد الإلكتروني وكلمة المرور.');
      return;
    }
    setState(() { _busy = true; _error = null; _notice = null; });
    try {
      if (!_registerMode) {
        await widget.auth.signIn(email: _email.text, password: _password.text);
        widget.onSignedIn();
      } else {
        await widget.auth.signUpOwner(email: _email.text, password: _password.text);
        if (mounted) {
          setState(() {
            _registerMode = false;
            _notice = 'أرسل Supabase رابط تأكيد إلى بريدك. افتح الرابط أولاً، ثم سجّل الدخول من هنا.';
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _registerMode ? 'إنشاء حساب المالك' : 'تسجيل دخول الإدارة';
    final action = _registerMode ? 'إنشاء الحساب وإرسال رابط التأكيد' : 'دخول آمن';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.admin_panel_settings_rounded, size: 64, color: Color(0xFF7548E8)),
                  const SizedBox(height: 18),
                  Text('HALAWIN', textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text('ADMIN CONSOLE', textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(letterSpacing: 2)),
                  const SizedBox(height: 32),
                  Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.right),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.email_outlined), border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      labelText: 'كلمة المرور',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        onPressed: () => setState(() => _obscure = !_obscure),
                        icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                      ),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  if (_notice != null) ...[
                    const SizedBox(height: 10),
                    Text(_notice!, style: const TextStyle(color: Color(0xFF16877E)), textAlign: TextAlign.right),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.right),
                  ],
                  const SizedBox(height: 18),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Padding(
                      padding: const EdgeInsets.all(13),
                      child: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(action),
                    ),
                  ),
                  TextButton(
                    onPressed: _busy ? null : () => setState(() {
                      _registerMode = !_registerMode;
                      _error = null;
                      _notice = null;
                    }),
                    child: Text(_registerMode ? 'لدي حساب بالفعل — تسجيل الدخول' : 'إنشاء حساب المالك لأول مرة'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'تفعيل صلاحية المالك الأول مقيد بالبريد المعتمد والتحقق من البريد، ولا يمكن إنشاء مدير أعلى آخر من هذا المسار.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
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
