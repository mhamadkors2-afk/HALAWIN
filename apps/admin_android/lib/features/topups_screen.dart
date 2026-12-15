import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class TopupsScreen extends StatefulWidget {
  const TopupsScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<TopupsScreen> createState() => _TopupsScreenState();
}

class _TopupsScreenState extends State<TopupsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _orders = [];
  bool _busy = false;
  final TextEditingController _userQuery = TextEditingController();
  final TextEditingController _tokenAmount = TextEditingController(text: '100');
  final TextEditingController _grantReason = TextEditingController(text: 'باقة شحن توكن من الإدارة');
  List<Map<String, dynamic>> _userResults = [];
  Map<String, dynamic>? _selectedUser;
  bool _searchingUsers = false;

  @override
  void dispose() {
    _userQuery.dispose();
    _tokenAmount.dispose();
    _grantReason.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await widget.auth.getTopups();
      if (mounted) setState(() => _orders = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _review(Map<String, dynamic> order, String decision) async {
    final approved = decision == 'approve';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approved ? 'اعتماد طلب الشحن؟' : 'رفض طلب الشحن؟'),
        content: Text(approved
          ? 'تأكدت من وصول التحويل فعلياً؟ سيُضاف ${order['tokens_to_credit'] ?? '—'} توكنز إلى حساب المستخدم.'
          : 'هل تريد رفض هذا الطلب؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(approved ? 'تأكيد الاعتماد' : 'تأكيد الرفض')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.reviewTopup(orderId: order['id'].toString(), decision: decision);
      await _refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(approved ? 'تم اعتماد الطلب.' : 'تم رفض الطلب.')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchAccounts() async {
    final query = _userQuery.text.trim();
    if (query.length < 3) {
      setState(() { _userResults = []; _selectedUser = null; });
      return;
    }
    setState(() { _searchingUsers = true; _error = null; });
    try {
      final rows = await widget.auth.searchUsers(query: query);
      if (mounted) setState(() { _userResults = rows; _selectedUser = null; });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _searchingUsers = false);
    }
  }

  Future<void> _issueTokenPackage() async {
    final user = _selectedUser;
    final tokens = int.tryParse(_tokenAmount.text.trim());
    final reason = _grantReason.text.trim();
    if (user == null || user['id'] == null) {
      setState(() => _error = 'ابحث عن الحساب وحدده أولاً.');
      return;
    }
    if (tokens == null || tokens < 1 || tokens > 1000000000) {
      setState(() => _error = 'أدخل كمية توكنز صحيحة.');
      return;
    }
    if (reason.length < 3) {
      setState(() => _error = 'أدخل سبب إصدار الباقة.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إصدار باقة توكن للحساب'),
        content: Text('سيتم إضافة $tokens توكنز إلى حساب ${user['display_name'] ?? user['phone_e164'] ?? 'المستخدم'} عبر سجل المحفظة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد الإصدار')),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.adjustUserTokens(
        userId: user['id'].toString(),
        tokens: tokens,
        reason: reason,
        idempotencyKey: 'admin-package-${DateTime.now().microsecondsSinceEpoch}',
      );
      if (!mounted) return;
      setState(() {
        _selectedUser = null;
        _userResults = [];
        _userQuery.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم إصدار باقة $tokens توكنز للحساب.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(dynamic value) {
    final number = num.tryParse(value?.toString() ?? '');
    if (number == null) return value?.toString() ?? '—';
    return number.toStringAsFixed(number.truncateToDouble() == number ? 0 : 2);
  }

  @override
  Widget build(BuildContext context) {
    final pending = _orders.where((o) => o['status'] == 'pending').length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('طلبات الشحن والتوكنز'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh))],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                const Icon(Icons.pending_actions, color: Color(0xFF7548E8), size: 30),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('طلبات بانتظار المراجعة'),
                  Text('$pending', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
                ])),
                Text('الإجمالي: ${_orders.length}'),
              ]),
            )),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Row(children: [
                    Icon(Icons.token_rounded, color: Color(0xFF35F4E2), size: 26),
                    SizedBox(width: 9),
                    Expanded(child: Text('إصدار باقة توكن لحساب', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17))),
                  ]),
                  const SizedBox(height: 7),
                  const Text('اختر حساباً ثم حدد كمية التوكنز. تتم الإضافة من خلال سجل الاقتصاد مع تسجيل السبب.'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _userQuery,
                    decoration: InputDecoration(
                      labelText: 'البحث برقم الهاتف أو اسم الحساب',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: IconButton(
                        onPressed: _searchingUsers || _busy ? null : _searchAccounts,
                        icon: _searchingUsers ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.arrow_forward_rounded),
                      ),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _searchAccounts(),
                  ),
                  if (_userResults.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ..._userResults.map((user) => ListTile(
                      dense: true,
                      selected: _selectedUser?['id']?.toString() == user['id']?.toString(),
                      leading: const CircleAvatar(child: Icon(Icons.person_rounded)),
                      title: Text(user['display_name']?.toString() ?? 'مستخدم'),
                      subtitle: Text(user['phone_e164']?.toString() ?? user['public_id']?.toString() ?? ''),
                      trailing: _selectedUser?['id']?.toString() == user['id']?.toString()
                          ? const Icon(Icons.check_circle, color: Color(0xFF35F4E2))
                          : null,
                      onTap: () => setState(() => _selectedUser = user),
                    )),
                  ],
                  if (_selectedUser != null) ...[
                    const SizedBox(height: 8),
                    Text('الحساب المحدد: ${_selectedUser!['display_name'] ?? _selectedUser!['phone_e164'] ?? ''}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Wrap(spacing: 7, runSpacing: 7, children: [100, 250, 500, 1000, 2500].map((amount) =>
                      ActionChip(
                        label: Text('$amount توكن'),
                        onPressed: _busy ? null : () => setState(() => _tokenAmount.text = amount.toString()),
                      )).toList()),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _tokenAmount,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'كمية التوكنز في الباقة'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _grantReason,
                      decoration: const InputDecoration(labelText: 'سبب الإصدار / اسم الباقة'),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _busy ? null : _issueTokenPackage,
                      icon: const Icon(Icons.card_giftcard_rounded),
                      label: Text(_busy ? 'جارٍ إصدار الباقة...' : 'إصدار الباقة وإضافة التوكنز'),
                    ),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 14),
            if (_error != null) Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
            if (_loading) const Padding(
              padding: EdgeInsets.all(36),
              child: Center(child: CircularProgressIndicator()),
            ) else if (_orders.isEmpty) const Padding(
              padding: EdgeInsets.all(32),
              child: Text('لا توجد طلبات شحن حالياً.', textAlign: TextAlign.center),
            ) else ..._orders.map((order) {
              final status = order['status']?.toString() ?? 'unknown';
              final pendingOrder = status == 'pending';
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(
                        (order['display_name'] ?? 'مستخدم جديد').toString(),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      )),
                      Chip(
                        label: Text(status == 'pending' ? 'قيد المراجعة' : status == 'approved' ? 'مقبول' : 'مرفوض'),
                        backgroundColor: status == 'pending' ? const Color(0xFFFFF1D9) : status == 'approved' ? const Color(0xFFE0F6ED) : const Color(0xFFFFE6E6),
                      ),
                    ]),
                    Text((order['phone_e164'] ?? '—').toString(), textDirection: TextDirection.ltr),
                    const Divider(height: 22),
                    _row('المبلغ المحوّل', '${_money(order['payable_amount_syp'])} ل.س'),
                    _row('التوكنز المطلوبة', _money(order['tokens_to_credit'])),
                    _row('رقم التحويل', (order['transfer_reference'] ?? '—').toString()),
                    _row('تاريخ الطلب', (order['created_at'] ?? '—').toString()),
                    if (pendingOrder) ...[
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: FilledButton.icon(
                          onPressed: _busy ? null : () => _review(order, 'approve'),
                          icon: const Icon(Icons.check),
                          label: const Text('قبول وإضافة'),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _review(order, 'reject'),
                          icon: const Icon(Icons.close),
                          label: const Text('رفض'),
                        )),
                      ]),
                    ],
                  ]),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(children: [
      Expanded(child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
      Flexible(child: Text(value, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w700))),
    ]),
  );
}
