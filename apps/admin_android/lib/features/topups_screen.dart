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
