import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class MarketAdminScreen extends StatefulWidget {
  const MarketAdminScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<MarketAdminScreen> createState() => _MarketAdminScreenState();
}

class _MarketAdminScreenState extends State<MarketAdminScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _code = TextEditingController();
  final _title = TextEditingController();
  final _description = TextEditingController();
  final _image = TextEditingController();
  final _price = TextEditingController(text: '10');
  final _stock = TextEditingController();
  final _sponsor = TextEditingController();
  bool _active = false;
  String _funding = 'admin';
  String? _editingId;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _orders = [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _code.dispose();
    _title.dispose();
    _description.dispose();
    _image.dispose();
    _price.dispose();
    _stock.dispose();
    _sponsor.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await Future.wait([widget.auth.getMarketProducts(), widget.auth.getMarketOrders()]);
      if (mounted) setState(() {
        _products = result[0];
        _orders = result[1];
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _edit(Map<String, dynamic> p) {
    setState(() {
      _editingId = p['id']?.toString();
      _code.text = p['code']?.toString() ?? '';
      _title.text = p['title']?.toString() ?? '';
      _description.text = p['description']?.toString() ?? '';
      _image.text = p['image_url']?.toString() ?? '';
      _price.text = p['token_price']?.toString() ?? '0';
      _stock.text = p['stock_total']?.toString() ?? '';
      _funding = p['funding_source']?.toString() ?? 'admin';
      _sponsor.text = p['sponsor_name']?.toString() ?? '';
      _active = p['is_active'] == true;
    });
    _tabs.animateTo(0);
  }

  void _reset() {
    setState(() {
      _editingId = null;
      _code.clear();
      _title.clear();
      _description.clear();
      _image.clear();
      _price.text = '10';
      _stock.clear();
      _sponsor.clear();
      _funding = 'admin';
      _active = false;
    });
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || (_editingId == null && _code.text.trim().length < 2)) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.saveMarketProduct(
        id: _editingId,
        code: _code.text.trim().toLowerCase(),
        title: _title.text.trim(),
        description: _description.text.trim(),
        imageUrl: _image.text,
        tokenPrice: int.tryParse(_price.text) ?? 0,
        stockTotal: _stock.text.trim().isEmpty ? null : int.tryParse(_stock.text),
        fundingSource: _funding,
        sponsorName: _sponsor.text,
        isActive: _active,
      );
      _reset();
      await _refresh();
      if (mounted) _message('تم حفظ المنتج.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askDeliveryReference() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مرجع التسليم'),
        content: TextField(controller: controller, decoration: const InputDecoration(labelText: 'رقم إثبات التسليم')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _review(Map<String, dynamic> order, String action) async {
    String? reference;
    if (action == 'deliver') {
      reference = await _askDeliveryReference();
      if (reference == null || reference.length < 3) return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(action == 'cancel' ? 'إلغاء الطلب وإعادة التوكنز؟' : 'تأكيد تحديث الطلب؟'),
        content: Text(action == 'cancel' ? 'سيُعاد رصيد التوكنز إلى المستخدم ويُعاد المخزون.' : 'سيتم تحديث حالة الطلب.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await widget.auth.reviewMarketOrder(id: order['id'].toString(), action: action, deliveryReference: reference);
      await _refresh();
      if (mounted) _message('تم تحديث حالة الطلب.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  String _status(String raw) => switch (raw) {
    'pending_review' => 'قيد المراجعة',
    'approved' => 'تمت الموافقة',
    'ready_for_delivery' => 'جاهز للتسليم',
    'delivered' => 'تم التسليم',
    'cancelled' => 'ملغى',
    _ => raw,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المتجر والمخزون'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
        bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'المنتجات'), Tab(text: 'الطلبات')]),
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
        if (_error != null) Material(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!))),
        Expanded(child: TabBarView(controller: _tabs, children: [_productsTab(), _ordersTab()])),
      ]),
    );
  }

  Widget _productsTab() => ListView(padding: const EdgeInsets.all(14), children: [
    Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_editingId == null ? 'إضافة منتج' : 'تعديل منتج', style: const TextStyle(fontWeight: FontWeight.w900)),
      TextField(controller: _code, enabled: _editingId == null, decoration: const InputDecoration(labelText: 'رمز المنتج')),
      const SizedBox(height: 8),
      TextField(controller: _title, decoration: const InputDecoration(labelText: 'اسم المنتج')),
      const SizedBox(height: 8),
      TextField(controller: _description, maxLines: 2, decoration: const InputDecoration(labelText: 'الوصف')),
      const SizedBox(height: 8),
      TextField(controller: _image, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'رابط الصورة HTTPS')),
      const SizedBox(height: 8),
      TextField(controller: _price, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر بالتوكنز')),
      const SizedBox(height: 8),
      TextField(controller: _stock, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'المخزون (فارغ = غير محدود)')),
      const SizedBox(height: 8),
      DropdownButtonFormField<String>(
        initialValue: _funding,
        decoration: const InputDecoration(labelText: 'مصدر التمويل'),
        items: const [
          DropdownMenuItem(value: 'admin', child: Text('الإدارة')),
          DropdownMenuItem(value: 'sponsor', child: Text('راعٍ')),
          DropdownMenuItem(value: 'shared', child: Text('مشترك')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _funding = v ?? 'admin'),
      ),
      if (_funding == 'sponsor') TextField(controller: _sponsor, decoration: const InputDecoration(labelText: 'اسم الراعي')),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: _active, onChanged: _busy ? null : (v) => setState(() => _active = v), title: const Text('إتاحة المنتج للمستخدمين')),
      Row(children: [
        Expanded(child: FilledButton(onPressed: _busy ? null : _save, child: const Text('حفظ المنتج'))),
        if (_editingId != null) ...[const SizedBox(width: 8), OutlinedButton(onPressed: _busy ? null : _reset, child: const Text('إلغاء'))],
      ]),
    ]))),
    Text('المنتجات المسجلة • ${_products.length}', style: Theme.of(context).textTheme.titleMedium),
    ..._products.map((p) => Card(child: ListTile(
      leading: const Icon(Icons.inventory_2_outlined),
      title: Text(p['title']?.toString() ?? ''),
      subtitle: Text('${p['token_price']} توكنز • ${p['stock_total'] == null ? 'مخزون غير محدود' : 'متبقي ${p['stock_remaining']}'}'),
      trailing: IconButton(onPressed: _busy ? null : () => _edit(p), icon: const Icon(Icons.edit_outlined)),
    ))),
  ]);

  Widget _ordersTab() => RefreshIndicator(
    onRefresh: _refresh,
    child: _orders.isEmpty
      ? ListView(children: const [SizedBox(height: 130), Center(child: Text('لا توجد طلبات حتى الآن.'))])
      : ListView(padding: const EdgeInsets.all(14), children: _orders.map((order) {
          final status = order['status']?.toString() ?? '';
          final next = status == 'pending_review' ? 'approve' : status == 'approved' ? 'ready' : status == 'ready_for_delivery' ? 'deliver' : null;
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(order['product_title_snapshot']?.toString() ?? 'طلب متجر', style: const TextStyle(fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text('${order['display_name'] ?? order['phone_e164'] ?? ''} • الكمية ${order['quantity']} • ${order['token_total']} توكنز'),
            Text('الحالة: ${_status(status)}'),
            if (order['delivery_reference'] != null) Text('مرجع التسليم: ${order['delivery_reference']}'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              if (next != null) FilledButton(onPressed: _busy ? null : () => _review(order, next), child: Text(next == 'approve' ? 'اعتماد الطلب' : next == 'ready' ? 'جاهز للتسليم' : 'تأكيد التسليم')),
              if (status == 'pending_review' || status == 'approved' || status == 'ready_for_delivery')
                OutlinedButton(onPressed: _busy ? null : () => _review(order, 'cancel'), child: const Text('إلغاء وإعادة التوكنز')),
            ]),
          ])));
        }).toList(),
      ),
  );
}
