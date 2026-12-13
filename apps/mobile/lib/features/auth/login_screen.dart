import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/auth/neon_auth_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.authService,
    required this.onAuthenticated,
  });

  final NeonAuthService authService;
  final VoidCallback onAuthenticated;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _isRegister = false;
  bool _busy = false;
  bool _obscure = true;
  String? _message;
  bool _messageIsError = true;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _message = null;
    });

    try {
      if (_isRegister) {
        await widget.authService.signUp(
          name: _name.text,
          email: _email.text,
          password: _password.text,
        );
      } else {
        await widget.authService.signIn(
          email: _email.text,
          password: _password.text,
        );
      }

      final session = await widget.authService.getSession();
      if (session == null || session['user'] == null) {
        setState(() {
          _message =
              'تم إرسال طلب الحساب. إذا طُلب منك تأكيد البريد الإلكتروني فأكمل التحقق ثم سجّل الدخول.';
          _messageIsError = false;
        });
      } else {
        // The API grants super_admin only when this verified email matches
        // HALAWIN_OWNER_EMAIL and no first owner has already been claimed.
        try {
          await widget.authService.claimFirstOwner();
        } catch (_) {
          // Ordinary users and already-claimed installations continue normally.
        }
        widget.onAuthenticated();
      }
    } on DioException catch (error) {
      final data = error.response?.data;
      final serverMessage = data is Map ? data['message'] : null;
      setState(() {
        _message = serverMessage is String
            ? serverMessage
            : 'تعذر إكمال العملية. تحقق من البيانات أو حاول لاحقاً.';
        _messageIsError = true;
      });
    } catch (_) {
      setState(() {
        _message = 'تعذر الاتصال بخدمة الحسابات. تحقق من اتصال الإنترنت.';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                elevation: 3,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),
                        const Text(
                          'HALAWIN',
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: Color(0xFF81245F),
                            fontSize: 30,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'PLAY • CONNECT • WIN',
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: Color(0xFFC69A45),
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 26),
                        Text(
                          _isRegister ? 'إنشاء حساب جديد' : 'تسجيل الدخول',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 20),
                        if (_isRegister) ...[
                          TextFormField(
                            controller: _name,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              labelText: 'الاسم الظاهر',
                              prefixIcon: Icon(Icons.person_outline),
                              border: OutlineInputBorder(),
                            ),
                            validator: (value) => value == null ||
                                    value.trim().isEmpty
                                ? 'أدخل اسمك'
                                : null,
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'البريد الإلكتروني',
                            prefixIcon: Icon(Icons.email_outlined),
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) {
                            if (value == null ||
                                !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                    .hasMatch(value.trim())) {
                              return 'أدخل بريداً إلكترونياً صحيحاً';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _password,
                          obscureText: _obscure,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'كلمة المرور',
                            prefixIcon: const Icon(Icons.lock_outline),
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                              icon: Icon(_obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined),
                            ),
                          ),
                          validator: (value) => value == null ||
                                  value.length < 8
                              ? 'كلمة المرور يجب ألا تقل عن 8 أحرف'
                              : null,
                        ),
                        if (_message != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            _message!,
                            style: TextStyle(
                              color: _messageIsError
                                  ? Colors.red.shade700
                                  : Colors.green.shade700,
                              height: 1.5,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _busy ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF81245F),
                            padding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                          child: Text(_busy
                              ? 'جارٍ التنفيذ...'
                              : _isRegister
                                  ? 'إنشاء الحساب'
                                  : 'دخول'),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                    _isRegister = !_isRegister;
                                    _message = null;
                                  }),
                          child: Text(_isRegister
                              ? 'لديك حساب؟ سجّل الدخول'
                              : 'ليس لديك حساب؟ أنشئ حساباً'),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'المحفظة داخلية وغير قابلة للسحب النقدي. النقاط والتوكنز وحدات غير نقدية.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
