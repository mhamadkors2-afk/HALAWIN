import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';
import 'topups_screen.dart';
import 'radio_room_admin_screen.dart';
import 'admin_economy_screen.dart';
import 'market_admin_screen.dart';
import 'content_admin_screen.dart';
import 'user_admin_screen.dart';
import 'finance_report_screen.dart';\nimport 'notifications_admin_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.auth, required this.onSignOut});
  final AdminAuthService auth;
  final VoidCallback onSignOut;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _admin = {};
  Map<String, dynamic> _dashboard = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final admin = await widget.auth.verifyAdmin();
      final dashboard = await widget.auth.getDashboard();
      if (!mounted) return;
      setState(() { _admin = admin; _dashboard = dashboard; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _findValue(Iterable<String> keys) {
    for (final source in [_dashboard, if (_dashboard['stats'] is Map) Map<String, dynamic>.from(_dashboard['stats'] as Map)]) {
      for (final key in keys) {
        final value = source[key];
        if (value != null && value is! Map && value is! List) return value.toString();
      }
    }
    return '—';
  }

  @override
  Widget build(BuildContext context) {
    final role = _admin['role'] ?? _admin['role_code'] ?? 'admin';
    return Scaffold(
      appBar: AppBar(
        title: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('HALAWIN Admin', style: TextStyle(fontWeight: FontWeight.w800)),
          Text('مركز إدارة المنصة', style: TextStyle(fontSize: 11)),
        ]),
        actions: [
          IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
          IconButton(onPressed: widget.onSignOut, icon: const Icon(Icons.logout), tooltip: 'تسجيل الخروج'),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                Container(width: 50, height: 50, decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFF21D4C2), Color(0xFF7548E8)]), borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: const Color(0xFF7548E8).withValues(alpha: .22), blurRadius: 14, offset: const Offset(0, 6))]), child: const Icon(Icons.admin_panel_settings_rounded, color: Colors.white, size: 28)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('مركز التحكم والإدارة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                  Text('جلسة إدارية • الصلاحية: $role'),
                ])),
                const Icon(Icons.verified_user_rounded, color: Color(0xFF21D4C2), size: 28),
              ]),
            )),
            const SizedBox(height: 16),
            if (_loading) const Padding(
              padding: EdgeInsets.all(36),
              child: Center(child: CircularProgressIndicator()),
            ) else if (_error != null) Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(children: [
                  const Icon(Icons.cloud_off_outlined, size: 36, color: Colors.orange),
                  const SizedBox(height: 8),
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _refresh, child: const Text('إعادة المحاولة')),
                ]),
              ),
            ) else ...[
              Text('نظرة عامة', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.65,
                children: [
                  _metric('المستخدمون', _findValue(['users','totalUsers','total_users']), Icons.people_alt_outlined),
                  _metric('المستخدمون النشطون', _findValue(['activeUsers','active_users']), Icons.people_outline),
                  _metric('طلبات معلّقة', _findValue(['pendingTopups','pending_topups']), Icons.pending_actions),
                  _metric('حركة الدفتر', _findValue(['ledgerTransactions','ledger_transactions']), Icons.receipt_long),
                ],
              ),
              const SizedBox(height: 18),
              Text('أقسام الإدارة', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              ...[
                ('المستخدمون', Icons.people_outline, 'إدارة الحسابات والحظر ومراجعة المستخدمين'),
                ('التقارير المالية', Icons.analytics_outlined, 'التدفقات النقدية والأرصدة والجوائز والمتجر'),
                ('الشحن والتوكنز', Icons.currency_exchange, 'مراجعة طلبات التحويل وإدارة أرصدة التوكنز'),
                ('الإحالات والاشتراكات', Icons.group_add_outlined, 'مراجعة الإحالات وخطط الاشتراك'),
                ('عجلة الجوائز', Icons.casino_outlined, 'الاحتمالات والمخزون والمطالبات'),
                ('المسابقات والفعاليات', Icons.emoji_events_outlined, 'إدارة الحملات والأنشطة'),
                ('المتجر والمخزون', Icons.storefront_outlined, 'إدارة المنتجات والمخزون والطلبات والتسليم'),
                ('الراديو والغرفة', Icons.graphic_eq, 'إدارة البث والغرفة الرسمية'),\n                ('الإشعارات العائمة', Icons.notifications_active_outlined, 'إرسال إشعارات فورية للمستخدمين أو للجميع'),
                ('الأمان والسجلات', Icons.security_outlined, 'الصلاحيات وسجل التدقيق'),
              ].map((item) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: item.$1 == 'الشحن والتوكنز'
                      ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => TopupsScreen(auth: widget.auth)))
                      : item.$1 == 'الراديو والغرفة'
                          ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RadioRoomAdminScreen(auth: widget.auth)))
                          : item.$1 == 'الإحالات والاشتراكات' || item.$1 == 'عجلة الجوائز'
                              ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AdminEconomyScreen(auth: widget.auth)))
                              : item.$1 == 'المتجر والمخزون'
                                  ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => MarketAdminScreen(auth: widget.auth)))
                                  : item.$1 == 'المسابقات والفعاليات'
                                      ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ContentAdminScreen(auth: widget.auth)))
                                      : item.$1 == 'المستخدمون'
                                          ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => UserAdminScreen(auth: widget.auth)))
                                          : item.$1 == 'التقارير المالية'
                                              ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FinanceReportScreen(auth: widget.auth)))
                                              : item.$1 == 'الإشعارات العائمة'
                                                  ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => NotificationsAdminScreen(auth: widget.auth)))
                                                  : null,
                  leading: Icon(item.$2, color: Theme.of(context).colorScheme.primary),
                  title: Text(item.$1, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(item.$3),
                  trailing: Icon(item.$1 == 'الشحن والتوكنز' || item.$1 == 'الراديو والغرفة' || item.$1 == 'الإحالات والاشتراكات' || item.$1 == 'عجلة الجوائز' || item.$1 == 'المتجر والمخزون' || item.$1 == 'المسابقات والفعاليات' || item.$1 == 'المستخدمون' || item.$1 == 'التقارير المالية' || item.$1 == 'الإشعارات العائمة' ? Icons.chevron_left_rounded : Icons.lock_outline, size: 19),
                ),
              )),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metric(String title, String value, IconData icon) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Container(width: 38, height: 38, decoration: BoxDecoration(color: const Color(0xFF21D4C2).withValues(alpha: .14), borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: const Color(0xFF21D4C2))),
        Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
        Text(title, style: Theme.of(context).textTheme.bodySmall),
      ]),
    ),
  );
}
