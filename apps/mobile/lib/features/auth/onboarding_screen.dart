import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import '../../core/auth/supabase_auth_service.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.authService, required this.onCompleted});
  final SupabaseAuthService authService;
  final VoidCallback onCompleted;
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _middle = TextEditingController();
  final _last = TextEditingController();
  int? _year, _month, _day;
  String? _gender, _message;
  bool _busy = false;

  @override
  void dispose() { _first.dispose(); _middle.dispose(); _last.dispose(); super.dispose(); }

  int get _daysInMonth => _year == null || _month == null ? 31 : DateTime(_year!, _month! + 1, 0).day;

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_year == null || _month == null || _day == null || _gender == null) {
      setState(() => _message = 'أكمل تاريخ الميلاد وحدد الجنس.');
      return;
    }
    final date = DateTime(_year!, _month!, _day!);
    if (date.isAfter(DateTime.now())) {
      setState(() => _message = 'تاريخ الميلاد غير صحيح.');
      return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final birth = '${_year!.toString().padLeft(4,'0')}-${_month!.toString().padLeft(2,'0')}-${_day!.toString().padLeft(2,'0')}';
      await widget.authService.completeOnboarding(
        firstName: _first.text.trim(), middleName: _middle.text.trim(),
        lastName: _last.text.trim(), birthDate: birth, gender: _gender!,
      );
      widget.onCompleted();
    } on DioException catch (error) {
      final code = error.response?.data is Map ? (error.response!.data as Map)['error'] : null;
      if (mounted) setState(() => _message = code == 'profile_already_completed'
          ? 'المعلومات الشخصية مسجلة مسبقاً.' : 'تعذر حفظ المعلومات. تحقق من البيانات وحاول مجدداً.');
    } catch (_) {
      if (mounted) setState(() => _message = 'تعذر الاتصال بالخادم.');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('إكمال بيانات الحساب')),
      body: SafeArea(child: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480),
          child: Card(child: Padding(padding: const EdgeInsets.all(22),
            child: Form(key: _formKey, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Icon(Icons.account_circle_outlined, size: 54, color: Color(0xFF7548E8)),
              const SizedBox(height: 10),
              const Text('معلوماتك الشخصية', textAlign: TextAlign.center,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              const Text('أكمل هذه البيانات مرة واحدة لإنشاء ملفك في HALAWIN.',
                textAlign: TextAlign.center),
              const SizedBox(height: 22),
              TextFormField(controller: _first, decoration: const InputDecoration(labelText: 'الاسم الأول', border: OutlineInputBorder()),
                validator: (v) => v == null || v.trim().isEmpty ? 'أدخل الاسم الأول' : null),
              const SizedBox(height: 12),
              TextFormField(controller: _middle, decoration: const InputDecoration(labelText: 'اسم الأب', border: OutlineInputBorder()),
                validator: (v) => v == null || v.trim().isEmpty ? 'أدخل اسم الأب' : null),
              const SizedBox(height: 12),
              TextFormField(controller: _last, decoration: const InputDecoration(labelText: 'الكنية', border: OutlineInputBorder()),
                validator: (v) => v == null || v.trim().isEmpty ? 'أدخل الكنية' : null),
              const SizedBox(height: 18),
              const Text('تاريخ الميلاد', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: DropdownButtonFormField<int>(
                  value: _year, decoration: const InputDecoration(labelText: 'السنة', border: OutlineInputBorder()),
                  items: List.generate(now.year - 1900 + 1, (i) => now.year - i)
                    .map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(),
                  onChanged: (v) => setState(() { _year = v; _day = null; }),
                )),
                const SizedBox(width: 8),
                Expanded(child: DropdownButtonFormField<int>(
                  value: _month, decoration: const InputDecoration(labelText: 'الشهر', border: OutlineInputBorder()),
                  items: List.generate(12, (i) => i + 1)
                    .map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(),
                  onChanged: (v) => setState(() { _month = v; _day = null; }),
                )),
                const SizedBox(width: 8),
                Expanded(child: DropdownButtonFormField<int>(
                  value: _day, decoration: const InputDecoration(labelText: 'اليوم', border: OutlineInputBorder()),
                  items: List.generate(_daysInMonth, (i) => i + 1)
                    .map((v) => DropdownMenuItem(value: v, child: Text('$v'))).toList(),
                  onChanged: (v) => setState(() => _day = v),
                )),
              ]),
              const SizedBox(height: 18),
              const Text('الجنس', style: TextStyle(fontWeight: FontWeight.w700)),
              RadioListTile<String>(value: 'male', groupValue: _gender, title: const Text('ذكر'),
                onChanged: (v) => setState(() => _gender = v), contentPadding: EdgeInsets.zero),
              RadioListTile<String>(value: 'female', groupValue: _gender, title: const Text('أنثى'),
                onChanged: (v) => setState(() => _gender = v), contentPadding: EdgeInsets.zero),
              if (_message != null) Padding(padding: const EdgeInsets.only(top: 8),
                child: Text(_message!, style: TextStyle(color: Colors.red.shade700))),
              const SizedBox(height: 18),
              FilledButton(onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                child: Text(_busy ? 'جارٍ الحفظ...' : 'حفظ وإكمال التسجيل')),
            ])),
          )),
        ),
      ))),
    );
  }
}
