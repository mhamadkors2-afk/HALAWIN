import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../core/auth/neon_auth_service.dart';
import '../../core/widgets/halawin_emblem.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.authService, required this.onAuthenticated});
  final NeonAuthService authService;
  final VoidCallback onAuthenticated;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _obscure = true;
  String? _message;
  bool _error = true;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? _phoneValidator(String? value) {
    final raw = (value ?? '').replaceAll(RegExp(r'[\s().-]'), '');
    final valid = RegExp(r'^(09\d{8}|9\d{8}|\+9639\d{8}|009639\d{8}|9639\d{8}).hasMatch(raw);
    return valid ? null : 'أدخل رقم هاتف سوري صحيحاً مثل 09XXXXXXXX';
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _busy = true; _message = null; });
    try {
      if (_register) {
        await widget.authService.signUp(phone: _phone.text, password: _password.text);
      } else {
        await widget.authService.signIn(phone: _phone.text, password: _password.text);
      }
      widget.onAuthenticated();
    } on DioException catch (error) {
      final data = error.response?.data;
      final code = data is Map ? data['error'] : null;
      final message = switch (code) {
        'phone_already_registered' => 'رقم الهاتف مسجل مسبقاً. سجّل الدخول بدلاً من إنشاء حساب جديد.',
        'invalid_credentials' => 'رقم الهاتف أو كلمة المرور غير صحيحة.',
        'rate_limited' => 'تم تجاوز عدد المحاولات. انتظر 15 دقيقة ثم حاول مجدداً.',
        'validation_error' => data is Map && data['message'] is String ? data['message'] as String : 'تحقق من رقم الهاتف وكلمة المرور.',
        _ => 'تعذر إكمال العملية. تحقق من البيانات وحاول مجدداً.',
      };
      if (mounted) setState(() { _message = message; _error = true; });
    } catch (_) {
      if (mounted) setState(() { _message = 'تعذر الاتصال بالخادم. تحقق من الإنترنت وحاول مجدداً.'; _error = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _brand(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const midnight = Color(0xFF17152F);
    const purple = Color(0xFF7548E8);
    const gold = Color(0xFFFFB547);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topRight, end: Alignment.bottomLeft,
          colors: dark ? const [Color(0xFF292044), midnight] : const [Color(0xFFF1ECFF), Colors.white],
        ),
        border: Border.all(color: gold.withValues(alpha: .42)),
        boxShadow: [BoxShadow(color: purple.withValues(alpha: .13), blurRadius: 20, offset: const Offset(0,8))],
      ),
      child: Column(children: [
        const HalawinEmblem(size: 56),
        const SizedBox(height: 8),
        Stack(alignment: Alignment.center, children: [
          Text('HALAWIN', textDirection: TextDirection.ltr, style: TextStyle(
            fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 2.4,
            foreground: Paint()..style=PaintingStyle.stroke..strokeWidth=1.5..color=gold)),
          Transform.translate(offset: const Offset(0,-2), child: Text('HALAWIN', textDirection: TextDirection.ltr,
            style: TextStyle(fontSize:30,fontWeight:FontWeight.w900,letterSpacing:2.4,
              color:dark?Colors.white:midnight,
              shadows:[Shadow(color:purple.withValues(alpha:.65),blurRadius:13,offset:const Offset(0,5))]))),
        ]),
        const SizedBox(height: 5),
        Text('PLAY • CONNECT • WIN', textDirection: TextDirection.ltr,
          style: TextStyle(color: dark ? gold : purple, fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 10)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(child: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440),
          child: Card(child: Padding(padding: const EdgeInsets.all(24),
            child: Form(key: _formKey, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _brand(context),
              const SizedBox(height: 24),
              Text(_register ? 'إنشاء حساب جديد' : 'تسجيل الدخول',
                textAlign: TextAlign.center, style: const TextStyle(fontSize:22,fontWeight:FontWeight.w900)),
              const SizedBox(height: 18),
              TextFormField(
                controller: _phone, keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr, textAlign: TextAlign.left,
                decoration: const InputDecoration(labelText:'رقم الهاتف السوري',hintText:'09XXXXXXXX',
                  prefixIcon:Icon(Icons.phone_android),border:OutlineInputBorder()),
                validator:_phoneValidator,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller:_password, obscureText:_obscure,
                decoration:InputDecoration(labelText:'كلمة المرور',prefixIcon:const Icon(Icons.lock_outline),
                  border:const OutlineInputBorder(),
                  suffixIcon:IconButton(onPressed:()=>setState(()=>_obscure=!_obscure),
                    icon:Icon(_obscure?Icons.visibility_outlined:Icons.visibility_off_outlined))),
                validator:(value)=>value==null||value.length<10?'كلمة المرور يجب ألا تقل عن 10 أحرف':null,
              ),
              if(_register)...[
                const SizedBox(height:14),
                TextFormField(controller:_confirm,obscureText:true,
                  decoration:const InputDecoration(labelText:'تأكيد كلمة المرور',prefixIcon:Icon(Icons.lock_reset),border:OutlineInputBorder()),
                  validator:(value)=>value!=_password.text?'كلمتا المرور غير متطابقتين':null),
              ],
              if(_message!=null)...[
                const SizedBox(height:14),
                Text(_message!,style:TextStyle(color:_error?Colors.red.shade700:Colors.green.shade700,height:1.5)),
              ],
              const SizedBox(height:20),
              FilledButton(onPressed:_busy?null:_submit,
                style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:16)),
                child:Text(_busy?'جارٍ التنفيذ...':_register?'إنشاء الحساب':'دخول')),
              const SizedBox(height:8),
              TextButton(onPressed:_busy?null:()=>setState((){
                _register=!_register;_message=null;_password.clear();_confirm.clear();
              }),child:Text(_register?'لديك حساب؟ سجّل الدخول':'ليس لديك حساب؟ أنشئ حساباً')),
              const SizedBox(height:8),
              Text('التسجيل لا يحتاج بريداً إلكترونياً. استخدم رقم هاتف سوري صحيحاً، واحتفظ بكلمة المرور. لا تتوفر استعادة عبر SMS قبل تفعيل مزود رسائل.',
                textAlign:TextAlign.center,style:TextStyle(color:colors.onSurfaceVariant,fontSize:11,height:1.6)),
            ])),
          )),
        ),
      )),
      ),
    );
  }
}
).hasMatch(raw);
    return valid ? null : 'أدخل رقم هاتف سوري صحيحاً مثل 09XXXXXXXX';
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _busy = true; _message = null; });
    try {
      if (_register) {
        await widget.authService.signUp(phone: _phone.text, password: _password.text);
      } else {
        await widget.authService.signIn(phone: _phone.text, password: _password.text);
      }
      widget.onAuthenticated();
    } on DioException catch (error) {
      final data = error.response?.data;
      final code = data is Map ? data['error'] : null;
      final message = switch (code) {
        'phone_already_registered' => 'رقم الهاتف مسجل مسبقاً. سجّل الدخول بدلاً من إنشاء حساب جديد.',
        'invalid_credentials' => 'رقم الهاتف أو كلمة المرور غير صحيحة.',
        'rate_limited' => 'تم تجاوز عدد المحاولات. انتظر 15 دقيقة ثم حاول مجدداً.',
        'validation_error' => data is Map && data['message'] is String ? data['message'] as String : 'تحقق من رقم الهاتف وكلمة المرور.',
        _ => 'تعذر إكمال العملية. تحقق من البيانات وحاول مجدداً.',
      };
      if (mounted) setState(() { _message = message; _error = true; });
    } catch (_) {
      if (mounted) setState(() { _message = 'تعذر الاتصال بالخادم. تحقق من الإنترنت وحاول مجدداً.'; _error = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _brand(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const midnight = Color(0xFF17152F);
    const purple = Color(0xFF7548E8);
    const gold = Color(0xFFFFB547);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topRight, end: Alignment.bottomLeft,
          colors: dark ? const [Color(0xFF292044), midnight] : const [Color(0xFFF1ECFF), Colors.white],
        ),
        border: Border.all(color: gold.withValues(alpha: .42)),
        boxShadow: [BoxShadow(color: purple.withValues(alpha: .13), blurRadius: 20, offset: const Offset(0,8))],
      ),
      child: Column(children: [
        const HalawinEmblem(size: 56),
        const SizedBox(height: 8),
        Stack(alignment: Alignment.center, children: [
          Text('HALAWIN', textDirection: TextDirection.ltr, style: TextStyle(
            fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: 2.4,
            foreground: Paint()..style=PaintingStyle.stroke..strokeWidth=1.5..color=gold)),
          Transform.translate(offset: const Offset(0,-2), child: Text('HALAWIN', textDirection: TextDirection.ltr,
            style: TextStyle(fontSize:30,fontWeight:FontWeight.w900,letterSpacing:2.4,
              color:dark?Colors.white:midnight,
              shadows:[Shadow(color:purple.withValues(alpha:.65),blurRadius:13,offset:const Offset(0,5))]))),
        ]),
        const SizedBox(height: 5),
        Text('PLAY • CONNECT • WIN', textDirection: TextDirection.ltr,
          style: TextStyle(color: dark ? gold : purple, fontWeight: FontWeight.w800, letterSpacing: 1.5, fontSize: 10)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(child: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440),
          child: Card(child: Padding(padding: const EdgeInsets.all(24),
            child: Form(key: _formKey, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _brand(context),
              const SizedBox(height: 24),
              Text(_register ? 'إنشاء حساب جديد' : 'تسجيل الدخول',
                textAlign: TextAlign.center, style: const TextStyle(fontSize:22,fontWeight:FontWeight.w900)),
              const SizedBox(height: 18),
              TextFormField(
                controller: _phone, keyboardType: TextInputType.phone,
                textDirection: TextDirection.ltr, textAlign: TextAlign.left,
                decoration: const InputDecoration(labelText:'رقم الهاتف السوري',hintText:'09XXXXXXXX',
                  prefixIcon:Icon(Icons.phone_android),border:OutlineInputBorder()),
                validator:_phoneValidator,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller:_password, obscureText:_obscure,
                decoration:InputDecoration(labelText:'كلمة المرور',prefixIcon:const Icon(Icons.lock_outline),
                  border:const OutlineInputBorder(),
                  suffixIcon:IconButton(onPressed:()=>setState(()=>_obscure=!_obscure),
                    icon:Icon(_obscure?Icons.visibility_outlined:Icons.visibility_off_outlined))),
                validator:(value)=>value==null||value.length<10?'كلمة المرور يجب ألا تقل عن 10 أحرف':null,
              ),
              if(_register)...[
                const SizedBox(height:14),
                TextFormField(controller:_confirm,obscureText:true,
                  decoration:const InputDecoration(labelText:'تأكيد كلمة المرور',prefixIcon:Icon(Icons.lock_reset),border:OutlineInputBorder()),
                  validator:(value)=>value!=_password.text?'كلمتا المرور غير متطابقتين':null),
              ],
              if(_message!=null)...[
                const SizedBox(height:14),
                Text(_message!,style:TextStyle(color:_error?Colors.red.shade700:Colors.green.shade700,height:1.5)),
              ],
              const SizedBox(height:20),
              FilledButton(onPressed:_busy?null:_submit,
                style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:16)),
                child:Text(_busy?'جارٍ التنفيذ...':_register?'إنشاء الحساب':'دخول')),
              const SizedBox(height:8),
              TextButton(onPressed:_busy?null:()=>setState((){
                _register=!_register;_message=null;_password.clear();_confirm.clear();
              }),child:Text(_register?'لديك حساب؟ سجّل الدخول':'ليس لديك حساب؟ أنشئ حساباً')),
              const SizedBox(height:8),
              Text('التسجيل لا يحتاج بريداً إلكترونياً. استخدم رقم هاتف سوري صحيحاً، واحتفظ بكلمة المرور. لا تتوفر استعادة عبر SMS قبل تفعيل مزود رسائل.',
                textAlign:TextAlign.center,style:TextStyle(color:colors.onSurfaceVariant,fontSize:11,height:1.6)),
            ])),
          )),
        ),
      )),
      ),
    );
  }
}
