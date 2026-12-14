import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class FinanceReportScreen extends StatefulWidget {
  const FinanceReportScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<FinanceReportScreen> createState() => _FinanceReportScreenState();
}

class _FinanceReportScreenState extends State<FinanceReportScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final result = await widget.auth.getFinanceSummary();
      if (mounted) setState(() => _data = result);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _value(String section, String key) {
    final map = _data[section];
    return map is Map ? map[key]?.toString() ?? '0' : '0';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('التقارير المالية والاقتصاد'), actions: [
        IconButton(onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh_rounded)),
      ]),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(padding: const EdgeInsets.all(14), children: [
                if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
                _section('التدفقات النقدية المسجلة', [
                  _metric('تحويلات شام كاش المعتمدة', '${_value('cashInflow','approvedTopupsSyp')} ل.س', Icons.payments_outlined),
                  _metric('طلبات شحن معلقة', _value('cashInflow','pendingTopupCount'), Icons.pending_actions),
                  _metric('عمليات شحن معتمدة', _value('cashInflow','approvedTopupCount'), Icons.verified_outlined),
                ]),
                _section('التزامات الاقتصاد الداخلي', [
                  _metric('إجمالي التوكنز المتداولة', _value('tokenEconomy','outstandingTokens'), Icons.token_rounded),
                  _metric('إجمالي نقاط المكافآت', _value('tokenEconomy','outstandingPoints'), Icons.stars_rounded),
                  _metric('أرصدة المحفظة الداخلية', '${_value('tokenEconomy','outstandingWalletSyp')} ل.س', Icons.account_balance_wallet_outlined),
                  _metric('توكنز صُدرت عبر الشحن', _value('tokenEconomy','tokensIssuedFromTopups'), Icons.add_card_rounded),
                ]),
                _section('الاشتراكات والمتجر', [
                  _metric('اشتراكات نشطة', _value('subscriptions','activeCount'), Icons.workspace_premium_outlined),
                  _metric('قيمة الاشتراكات بالتوكنز', _value('subscriptions','tokenValue'), Icons.receipt_long_outlined),
                  _metric('طلبات متجر معلقة', _value('marketplace','pendingOrders'), Icons.shopping_bag_outlined),
                  _metric('طلبات تم تسليمها', _value('marketplace','deliveredOrders'), Icons.local_shipping_outlined),
                  _metric('توكنز صُرفت في المتجر', _value('marketplace','tokensSpent'), Icons.storefront_outlined),
                ]),
                _section('الجوائز والمطالبات', [
                  _metric('مطالبات قيد المعالجة', _value('prizes','pendingClaims'), Icons.card_giftcard_outlined),
                  _metric('مطالبات نقدية معلقة (ل.س)', _value('prizes','pendingCashClaimsSyp'), Icons.account_balance_outlined),
                  _metric('تكلفة جوائز الإدارة المسلّمة (ل.س)', _value('prizes','deliveredAdminUnitCostSyp'), Icons.inventory_2_outlined),
                ]),
                Card(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Padding(padding: const EdgeInsets.all(14), child: Text(
                    _data['accountingNote']?.toString() ?? '',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5),
                  )),
                ),
              ]),
            ),
    );
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w900))),
      ...children,
    ]),
  );

  Widget _metric(String label, String value, IconData icon) => Card(
    margin: const EdgeInsets.only(bottom: 7),
    child: ListTile(
      leading: CircleAvatar(backgroundColor: const Color(0xFF21D4C2).withValues(alpha: .13), child: Icon(icon, color: const Color(0xFF21D4C2))),
      title: Text(label),
      trailing: Text(value, style: const TextStyle(fontWeight: FontWeight.w900)),
    ),
  );
}
