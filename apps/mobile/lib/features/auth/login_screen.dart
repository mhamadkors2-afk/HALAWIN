import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/auth/neon_auth_service.dart';
import '../../core/widgets/halawin_emblem.dart';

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
  final _otp = TextEditingController();

  bool _isRegister = false;
  bool _busy = false;
  bool _obscure = true;
  bool _awaitingVerification = false;
  String? _message;
  bool _messageIsError = true;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _otp.dispose();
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
        if (!mounted) return;
        setState(() {
          _awaitingVerification = true;
          _message = 'أرسلنا رمز تحقق إلى بريدك الإلكتروني. أدخله لإكمال إنشاء الحساب.';
          _messageIsError = false;
        });
      } else {
        await widget.authService.signIn(
          email: _email.text,
          password: _password.text,
        );
        await _finishAuthenticatedSession();
      }
    } on DioException catch (error) {
      final data = error.response?.data;
      final serverMessage = data is Map
          ? (data['message'] ?? data['error'])
          : null;
      if (!mounted) return;
      if (!_isRegister && error.response?.statusCode == 403) {
        setState(() {
          _awaitingVerification = true;
          _message = 'يبدو أن البريد يحتاج إلى تأكيد. أدخل رمز التحقق الذي أُرسل إليك.';
          _messageIsError = false;
        });
      } else {
        setState(() {
          _message = serverMessage is String
              ? serverMessage
              : 'تعذر إكمال العملية. تحقق من البيانات أو حاول لاحقاً.';
          _messageIsError = true;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذر الاتصال بخدمة الحسابات. تحقق من اتصال الإنترنت.';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyOtp() async {
    if (_otp.text.trim().length < 6) {
      setState(() {
        _message = 'أدخل رمز التحقق المكوّن من 6 أرقام.';
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.authService.verifyEmailOtp(
        email: _email.text,
        otp: _otp.text,
      );
      await _finishAuthenticatedSession();
    } on DioException catch (error) {
      final data = error.response?.data;
      final serverMessage = data is Map
          ? (data['message'] ?? data['error'])
          : null;
      if (!mounted) return;
      setState(() {
        _message = serverMessage is String
            ? serverMessage
            : 'رمز التحقق غير صحيح أو انتهت صلاحيته. أعد المحاولة أو اطلب رمزاً جديداً.';
        _messageIsError = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذر التحقق من الرمز. حاول مجدداً.';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resendOtp() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.authService.sendVerificationOtp(_email.text);
      if (!mounted) return;
      setState(() {
        _message = 'تم إرسال رمز تحقق جديد إلى بريدك.';
        _messageIsError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = 'تعذر إعادة إرسال الرمز. انتظر قليلاً ثم حاول مجدداً.';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishAuthenticatedSession() async {
    var session = await widget.authService.getSession();
    if (session == null || session['user'] == null) {
      await widget.authService.signIn(
        email: _email.text,
        password: _password.text,
      );
      session = await widget.authService.getSession();
    }
    if (session == null || session['user'] == null) {
      throw StateError('Verified account has no active session');
    }
    // Only the configured, verified owner email can claim the first owner role.
    try {
      await widget.authService.claimFirstOwner();
    } catch (_) {
      // Ordinary users and already-claimed installations continue normally.
    }
    if (mounted) widget.onAuthenticated();
  }

  Widget _loginBrandLockup(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const midnight = Color(0xFF17152F);
    const purple = Color(0xFF7548E8);
    const gold = Color(0xFFFFB547);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: dark
              ? const [Color(0xFF292044), midnight]
              : const [Color(0xFFF1ECFF), Color(0xFFFFFFFF)],
        ),
        border: Border.all(color: gold.withValues(alpha: .42)),
        boxShadow: [BoxShadow(color: purple.withValues(alpha: .13), blurRadius: 20, offset: const Offset(0, 8))],
      ),
      child: Column(
        children: [
          const HalawinEmblem(size: 58),
          const SizedBox(height: 9),
          Stack(
            alignment: Alignment.center,
            children: [
              Text('HALAWIN', textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontSize: 31, fontWeight: FontWeight.w900, letterSpacing: 2.4,
                  foreground: Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = gold,
                )),
              Transform.translate(
                offset: const Offset(0, -2),
                child: Text('HALAWIN', textDirection: TextDirection.ltr,
                  style: TextStyle(
                    fontSize: 31, fontWeight: FontWeight.w900, letterSpacing: 2.4,
                    color: dark ? Colors.white : midnight,
                    shadows: [
                      Shadow(color: purple.withValues(alpha: .65), blurRadius: 13, offset: const Offset(0, 5)),
                      Shadow(color: gold.withValues(alpha: .45), blurRadius: 2, offset: const Offset(0, 1)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('عالمك للترفيه والتواصل والجوائز',
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11)),
        ],
      ),
    );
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
                color: Theme.of(context).colorScheme.surface,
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
                        _loginBrandLockup(context),
                        const SizedBox(height: 8),
                        Text(
                          'PLAY • CONNECT • WIN',
                          textAlign: TextAlign.center,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.secondary,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4,
                            fontSize: 11,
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
                        if (_awaitingVerification) ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _otp,
                            keyboardType: TextInputType.number,
                            maxLength: 6,
                            textAlign: TextAlign.center,
                            decoration: const InputDecoration(
                              labelText: 'رمز التحقق من البريد',
                              hintText: '000000',
                              prefixIcon: Icon(Icons.mark_email_read_outlined),
                              border: OutlineInputBorder(),
                              counterText: '',
                            ),
                          ),
                        ],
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
                          onPressed: _busy ? null : (_awaitingVerification ? _verifyOtp : _submit),
                          style: FilledButton.styleFrom(
                            backgroundColor: Theme.of(context).colorScheme.primary,
                            padding: const EdgeInsets.symmetric(vertical: 15),
                          ),
                          child: Text(_busy
                              ? 'جارٍ التنفيذ...'
                              : _awaitingVerification
                                  ? 'تأكيد البريد الإلكتروني'
                                  : _isRegister
                                      ? 'إنشاء الحساب'
                                      : 'دخول'),
                        ),
                        const SizedBox(height: 12),
                        if (_awaitingVerification)
                          TextButton(
                            onPressed: _busy ? null : _resendOtp,
                            child: const Text('إعادة إرسال رمز التحقق'),
                          )
                        else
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
                        Text(
                          'المحفظة داخلية وغير قابلة للسحب النقدي. النقاط والتوكنز وحدات غير نقدية.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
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
