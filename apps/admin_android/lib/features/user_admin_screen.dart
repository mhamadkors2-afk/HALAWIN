import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class UserAdminScreen extends StatefulWidget {
  const UserAdminScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<UserAdminScreen> createState() => _UserAdminScreenState();
}

class _UserAdminScreenState extends State<UserAdminScreen> {
  final _query = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _status;
  List<Map<String, dynamic>> _users = [];

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await widget.auth.searchUsers(query: _query.text, status: _status);
      if (mounted) setState(() => _users = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> user) async {
    String status = user['status']?.toString() ?? 'active';
    final reason = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: const Text('تغيير حالة الحساب'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            initialValue: status,
            decoration: const InputDecoration(labelText: 'الحالة الجديدة'),
            items: const [
              DropdownMenuItem(value: 'active', child: Text('نشط')),
              DropdownMenuItem(value: 'restricted', child: Text('مقيّد')),
              DropdownMenuItem(value: 'suspended', child: Text('موقوف')),
              DropdownMenuItem(value: 'closed', child: Text('مغلق')),
            ],
            onChanged: (v) => setDialog(() => status = v ?? 'active'),
          ),
          const SizedBox(height: 8),
          TextField(controller: reason, maxLines: 2, decoration: const InputDecoration(labelText: 'سبب التغيير (إلزامي)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('حفظ')),
        ],
      )),
    );
    if (result != true || reason.text.trim().length < 3) { reason.dispose(); return; }
    setState(() => _busy = true);
    try {
      await widget.auth.updateUserStatus(userId: user['id'].toString(), status: status, reason: reason.text.trim());
      await _search();
      if (mounted) _message('تم تحديث حالة الحساب.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { reason.dispose(); if (mounted) setState(() => _busy = false); }
  }

  Future<void> _resetPassword(Map<String, dynamic> user) async {
    final password = TextEditingController();
    final confirm = TextEditingController();
    final reason = TextEditingController();
    String? validation;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: const Text('إعادة تعيين كلمة المرور'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('الحساب: ${user['display_name'] ?? user['phone_e164'] ?? 'مستخدم'}'),
          const SizedBox(height: 12),
          TextField(controller: password, obscureText: true, autofillHints: const [AutofillHints.newPassword],
            decoration: const InputDecoration(labelText: 'كلمة المرور الجديدة')),
          const SizedBox(height: 8),
          TextField(controller: confirm, obscureText: true,
            decoration: const InputDecoration(labelText: 'تأكيد كلمة المرور')),
          const SizedBox(height: 8),
          TextField(controller: reason, maxLines: 2,
            decoration: const InputDecoration(labelText: 'سبب إعادة التعيين')),
          if (validation != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(validation!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
          const SizedBox(height: 8),
          Text('سيتم إنهاء جميع جلسات هذا المستخدم، وسيحتاج إلى تسجيل الدخول بكلمة المرور الجديدة.',
            style: Theme.of(context).textTheme.bodySmall),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            if (password.text.length < 10 || password.text.length > 128) {
              setDialog(() => validation = 'كلمة المرور يجب أن تكون بين 10 و128 حرفاً.');
              return;
            }
            if (password.text != confirm.text) {
              setDialog(() => validation = 'كلمتا المرور غير متطابقتين.');
              return;
            }
            if (reason.text.trim().length < 3) {
              setDialog(() => validation = 'اكتب سبباً واضحاً لإعادة التعيين.');
              return;
            }
            Navigator.pop(context, true);
          }, child: const Text('تعيين كلمة المرور')),
        ],
      )),
    );
    if (result != true) {
      password.dispose(); confirm.dispose(); reason.dispose();
      return;
    }
    setState(() => _busy = true);
    try {
      final revoked = await widget.auth.resetCustomerPassword(
        userId: user['id'].toString(),
        password: password.text,
        reason: reason.text.trim(),
      );
      if (mounted) _message('تم تغيير كلمة المرور وإنهاء $revoked جلسة/جلسات قديمة.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      password.dispose(); confirm.dispose(); reason.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _adjustTokens(Map<String, dynamic> user) async {
    final amount = TextEditingController();
    final reason = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إضافة توكنز يدوية'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'عدد التوكنز')),
          const SizedBox(height: 8),
          TextField(controller: reason, maxLines: 2, decoration: const InputDecoration(labelText: 'سبب الإضافة')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد')),
        ],
      ),
    );
    final tokens = int.tryParse(amount.text);
    if (result != true || tokens == null || tokens < 1 || reason.text.trim().length < 3) {
      amount.dispose(); reason.dispose(); return;
    }
    setState(() => _busy = true);
    try {
      await widget.auth.adjustUserTokens(
        userId: user['id'].toString(),
        tokens: tokens,
        reason: reason.text.trim(),
        idempotencyKey: 'admin-token-${user['id']}-${DateTime.now().microsecondsSinceEpoch}',
      );
      await _search();
      if (mounted) _message('تمت إضافة التوكنز عبر دفتر الحسابات.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { amount.dispose(); reason.dispose(); if (mounted) setState(() => _busy = false); }
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  String _statusLabel(String raw) => switch (raw) {
    'active' => 'نشط',
    'restricted' => 'مقيّد',
    'suspended' => 'موقوف',
    'closed' => 'مغلق',
    _ => raw,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إدارة المستخدمين'), actions: [
        IconButton(onPressed: _loading || _busy ? null : _search, icon: const Icon(Icons.refresh_rounded)),
      ]),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(14), child: Column(children: [
          TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: 'ابحث بالاسم أو اسم المستخدم أو الهاتف',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: IconButton(onPressed: _loading ? null : _search, icon: const Icon(Icons.arrow_forward_rounded)),
            ),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'تصفية الحالة'),
            items: const [
              DropdownMenuItem(value: null, child: Text('كل الحالات')),
              DropdownMenuItem(value: 'active', child: Text('نشط')),
              DropdownMenuItem(value: 'restricted', child: Text('مقيّد')),
              DropdownMenuItem(value: 'suspended', child: Text('موقوف')),
              DropdownMenuItem(value: 'closed', child: Text('مغلق')),
            ],
            onChanged: _loading ? null : (v) { setState(() => _status = v); _search(); },
          ),
        ])),
        if (_error != null) Material(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!))),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _users.isEmpty
                  ? const Center(child: Text('لا توجد نتائج مطابقة.'))
                  : RefreshIndicator(
                      onRefresh: _search,
                      child: ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: _users.length,
                        itemBuilder: (context, index) {
                          final user = _users[index];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 9),
                            child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                              Row(children: [
                                const CircleAvatar(child: Icon(Icons.person_outline_rounded)),
                                const SizedBox(width: 10),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(user['display_name']?.toString() ?? user['phone_e164']?.toString() ?? 'مستخدم', style: const TextStyle(fontWeight: FontWeight.w900)),
                                  Text(user['phone_e164']?.toString() ?? '', style: Theme.of(context).textTheme.bodySmall),
                                ])),
                                Chip(label: Text(_statusLabel(user['status']?.toString() ?? ''))),
                              ]),
                              const SizedBox(height: 8),
                              Text('توكنز: ${user['token_balance'] ?? '0'} • نقاط: ${user['points_balance'] ?? '0'}'),
                              Text(user['profile_completed'] == true ? 'الملف مكتمل' : 'الملف غير مكتمل', style: Theme.of(context).textTheme.bodySmall),
                              const SizedBox(height: 8),
                              Wrap(spacing: 8, children: [
                                OutlinedButton.icon(onPressed: _busy ? null : () => _changeStatus(user), icon: const Icon(Icons.manage_accounts_outlined), label: const Text('حالة الحساب')),
                                FilledButton.tonalIcon(onPressed: _busy ? null : () => _adjustTokens(user), icon: const Icon(Icons.add_card_rounded), label: const Text('إضافة توكنز')),
                                OutlinedButton.icon(onPressed: _busy ? null : () => _resetPassword(user), icon: const Icon(Icons.lock_reset_rounded), label: const Text('إعادة كلمة المرور')),
                              ]),
                            ])),
                          );
                        },
                      ),
                    ),
        ),
      ]),
    );
  }
}
