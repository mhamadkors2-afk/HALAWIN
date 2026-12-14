import 'package:flutter/material.dart';
import '../../core/auth/supabase_auth_service.dart';

class MarketplaceScreen extends StatefulWidget {
  const MarketplaceScreen({super.key, required this.auth, this.onBalancesChanged});
  final SupabaseAuthService auth;
  final Future<void> Function()? onBalancesChanged;

  @override
  State<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends State<MarketplaceScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String _balance = '0';
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _orders = [];
  final Map<String, int> _quantities = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        widget.auth.getMarketplace(),
        widget.auth.getMarketplaceOrders(),
      ]);
      final data = results[0] as Map<String, dynamic>;
      final products = data['products'] is List
          ? (data['products'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      if (mounted) setState(() {
        _products = products;
        _orders = results[1] as List<Map<String, dynamic>>;
        _balance = data['tokenBalance']?.toString() ?? '0';
        for (final p in products) {
          _quantities.putIfAbsent(p['id'].toString(), () => 1);
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _order(Map<String, dynamic> product) async {
    final id = product['id'].toString();
    final quantity = _quantities[id] ?? 1;
    final unit = int.tryParse(product['token_price']?.toString() ?? '') ?? 0;
    final discount = int.tryParse(product['discount_percent']?.toString() ?? '') ?? 0;
    final total = unit * quantity;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تأكيد طلب المنتج'),
        content: Text('طلب ${product['title']} بعدد $quantity مقابل $total توكنز${discount > 0 ? ' بعد خصم عضوية $discount%' : ''}. سيتم خصم التوكنز الآن ويبقى الطلب قيد مراجعة الإدارة والتجهيز.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('رجوع')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد الطلب')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() { _busy = true; _error = null; });
    try {
      final key = 'market-${id}-${DateTime.now().microsecondsSinceEpoch}';
      await widget.auth.placeMarketplaceOrder(productId: id, quantity: quantity, idempotencyKey: key);
      await _refresh();
      await widget.onBalancesChanged?.call();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تسجيل الطلب وخصم التوكنز.')));
      _tabs.animateTo(1);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
        title: const Text('متجر HALAWIN'),
        actions: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Center(child: Text('$_balance توكنز', style: const TextStyle(fontWeight: FontWeight.w800)))),
          IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded)),
        ],
        bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'المنتجات'), Tab(text: 'طلباتي')]),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              if (_error != null) Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!)),
              ),
              Expanded(child: TabBarView(controller: _tabs, children: [
                _productsTab(),
                _ordersTab(),
              ])),
            ]),
    );
  }

  Widget _productsTab() => RefreshIndicator(
    onRefresh: _refresh,
    child: _products.isEmpty
        ? ListView(children: const [SizedBox(height: 130), Center(child: Text('لا توجد منتجات متاحة حالياً.'))])
        : ListView.builder(
            padding: const EdgeInsets.all(14),
            itemCount: _products.length,
            itemBuilder: (context, index) {
              final product = _products[index];
              final id = product['id'].toString();
              final quantity = _quantities[id] ?? 1;
              final price = int.tryParse(product['token_price']?.toString() ?? '') ?? 0;
              final listPrice = int.tryParse(product['list_token_price']?.toString() ?? '') ?? price;
              final discount = int.tryParse(product['discount_percent']?.toString() ?? '') ?? 0;
              final stock = product['stock_total'] == null ? 'متوفر' : 'المتاح: ${product['stock_remaining']}';
              final image = product['image_url']?.toString();
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                clipBehavior: Clip.antiAlias,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (image != null && image.startsWith('https://'))
                    Image.network(image, height: 150, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 70, child: Icon(Icons.image_not_supported_outlined)))
                  else
                    Container(height: 74, color: Theme.of(context).colorScheme.surfaceContainerHighest, child: const Icon(Icons.card_giftcard_rounded, size: 34)),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(product['title']?.toString() ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
                      if ((product['description']?.toString() ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text(product['description'].toString())),
                      const SizedBox(height: 8),
                      Row(children: [
                        if (discount > 0) ...[
                          Text('$listPrice', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant,
                            decoration: TextDecoration.lineThrough, fontSize: 12)),
                          const SizedBox(width: 6),
                        ],
                        Text('$price توكنز', style: const TextStyle(color: Color(0xFF7548E8), fontWeight: FontWeight.w900)),
                        if (discount > 0) ...[
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(color: const Color(0x1AFFB547), borderRadius: BorderRadius.circular(20)),
                            child: Text('خصم $discount%', style: const TextStyle(color: Color(0xFFB87913), fontSize: 10, fontWeight: FontWeight.w900)),
                          ),
                        ],
                        const Spacer(),
                        Text(stock, style: Theme.of(context).textTheme.bodySmall),
                      ]),
                      const SizedBox(height: 12),
                      Row(children: [
                        IconButton(onPressed: _busy || quantity <= 1 ? null : () => setState(() => _quantities[id] = quantity - 1), icon: const Icon(Icons.remove_circle_outline)),
                        Text('$quantity', style: const TextStyle(fontWeight: FontWeight.w900)),
                        IconButton(onPressed: _busy || (product['stock_total'] != null && quantity >= (int.tryParse(product['stock_remaining'].toString()) ?? 0)) ? null : () => setState(() => _quantities[id] = quantity + 1), icon: const Icon(Icons.add_circle_outline)),
                        const Spacer(),
                        FilledButton(onPressed: _busy ? null : () => _order(product), child: Text('اطلب • ${price * quantity}')),
                      ]),
                    ]),
                  ),
                ]),
              );
            },
          ),
  );

  Widget _ordersTab() => RefreshIndicator(
    onRefresh: _refresh,
    child: _orders.isEmpty
        ? ListView(children: const [SizedBox(height: 130), Center(child: Text('لم تسجل أي طلبات بعد.'))])
        : ListView(
            padding: const EdgeInsets.all(14),
            children: _orders.map((order) => Card(child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.shopping_bag_outlined)),
              title: Text(order['product_title_snapshot']?.toString() ?? 'طلب'),
              subtitle: Text('الكمية: ${order['quantity']} • ${order['token_total']} توكنز\n${_status(order['status']?.toString() ?? '')}'),
              isThreeLine: true,
              trailing: order['status'] == 'delivered' ? const Icon(Icons.check_circle, color: Colors.green) : const Icon(Icons.hourglass_top_rounded),
            ))).toList(),
          ),
  );
}
