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
  final _otp = TextEditingController();
  bool _busy = false;
  bool _obscure = true;
  bool _registerMode = false;
  bool _awaitingOtp = false;
  String? _error;
  String? _notice;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _otp.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'أدخل البريد الإلكتروني وكلمة المرور.');
      return;
    }
    if (_registerMode && _awaitingOtp && _otp.text.trim().length < 4) {
      setState(() => _error = 'أدخل رمز التحقق المرسل إلى بريد المالك.');
      return;
    }
    setState(() { _busy = true; _error = null; _notice = null; });
    try {
      if (!_registerMode) {
        await widget.auth.signIn(email: _email.text, password: _password.text);
        widget.onSignedIn();
      } else if (!_awaitingOtp) {
        await widget.auth.signUpOwner(email: _email.text, password: _password.text);
        if (mounted) {
          setState(() {
            _awaitingOtp = true;
            _notice = 'أرسل Neon Auth رمز تحقق إلى بريدك. أدخل الرمز لإكمال تفعيل حساب المالك.';
          });
        }
      } else {
        await widget.auth.verifyOwnerEmail(email: _email.text, otp: _otp.text);
        await widget.auth.signIn(email: _email.text, password: _password.text);
        widget.onSignedIn();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = _registerMode
        ? (_awaitingOtp ? 'تأكيد البريد الإلكتروني' : 'إنشاء حساب المالك')
        : 'تسجيل دخول الإدارة';
    final action = _registerMode
        ? (_awaitingOtp ? 'تأكيد الرمز وتفعيل الإدارة' : 'إنشاء الحساب وإرسال الرمز')
        : 'دخول آمن';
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
                    readOnly: _awaitingOtp,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.email_outlined), border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  if (!_awaitingOtp) TextField(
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
                  if (_awaitingOtp) ...[
                    TextField(
                      controller: _otp,
                      keyboardType: TextInputType.number,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'رمز التحقق OTP', prefixIcon: Icon(Icons.mark_email_read_outlined), border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    TextButton(onPressed: _busy ? null : () => setState(() { _awaitingOtp = false; _otp.clear(); }), child: const Text('العودة إلى بيانات الحساب')),
                  ],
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
                  if (!_awaitingOtp) TextButton(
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
