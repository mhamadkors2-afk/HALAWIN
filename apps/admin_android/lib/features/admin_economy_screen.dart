import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class AdminEconomyScreen extends StatefulWidget {
  const AdminEconomyScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<AdminEconomyScreen> createState() => _AdminEconomyScreenState();
}

class _AdminEconomyScreenState extends State<AdminEconomyScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _referralSettings = {};
  List<Map<String, dynamic>> _referrals = [];
  List<Map<String, dynamic>> _plans = [];
  Map<String, dynamic> _wheelConfig = {};
  List<Map<String, dynamic>> _versions = [];
  List<Map<String, dynamic>> _claims = [];

  final _referrerTokens = TextEditingController(text: '0');
  final _referredTokens = TextEditingController(text: '0');
  final _referrerSpins = TextEditingController(text: '0');
  final _referredSpins = TextEditingController(text: '0');
  bool _referralsEnabled = false;

  final _planCode = TextEditingController();
  final _planTitle = TextEditingController();
  final _planDuration = TextEditingController(text: '30');
  final _planPrice = TextEditingController(text: '0');
  final _planSpins = TextEditingController(text: '0');
  final _planBadgeKey = TextEditingController(text: 'member');
  final _planBadgeColor = TextEditingController(text: '#7548E8');
  final _planDiscount = TextEditingController(text: '0');
  final _planBenefits = TextEditingController();
  String _planCommentStyle = 'highlight';\n  String _planProfileFrame = 'none';\n  String _planCommentFrame = 'standard';
  String? _editingPlanId;
  bool _planActive = false;

  final _wheelCost = TextEditingController(text: '0');
  final _dailySpins = TextEditingController(text: '0');
  bool _wheelEnabled = false;
  String? _versionId;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _referrerTokens.dispose();
    _referredTokens.dispose();
    _referrerSpins.dispose();
    _referredSpins.dispose();
    _planCode.dispose();
    _planTitle.dispose();
    _planDuration.dispose();
    _planPrice.dispose();
    _planSpins.dispose();
    _planBadgeKey.dispose();
    _planBadgeColor.dispose();
    _planDiscount.dispose();
    _planBenefits.dispose();
    _wheelCost.dispose();
    _dailySpins.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        widget.auth.getAdminReferrals(),
        widget.auth.getSubscriptionPlans(),
        widget.auth.getAdminWheel(),
        widget.auth.getWheelVersions(),
        widget.auth.getPrizeClaims(),
      ]);
      final referralData = results[0] as Map<String, dynamic>;
      final settings = referralData['settings'] is Map
          ? Map<String, dynamic>.from(referralData['settings'] as Map)
          : <String, dynamic>{};
      final referrals = referralData['referrals'] is List
          ? (referralData['referrals'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final wheelData = results[2] as Map<String, dynamic>;
      final config = wheelData['config'] is Map
          ? Map<String, dynamic>.from(wheelData['config'] as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _referralSettings = settings;
        _referrals = referrals;
        _plans = results[1] as List<Map<String, dynamic>>;
        _wheelConfig = config;
        _versions = results[3] as List<Map<String, dynamic>>;
        _claims = results[4] as List<Map<String, dynamic>>;
        _referralsEnabled = settings['enabled'] == true;
        _referrerTokens.text = settings['referrer_tokens']?.toString() ?? '0';
        _referredTokens.text = settings['referred_tokens']?.toString() ?? '0';
        _referrerSpins.text = settings['referrer_free_spins']?.toString() ?? '0';
        _referredSpins.text = settings['referred_free_spins']?.toString() ?? '0';
        _wheelEnabled = config['enabled'] == true;
        _wheelCost.text = config['token_cost']?.toString() ?? '0';
        _dailySpins.text = config['daily_free_spins']?.toString() ?? '0';
        _versionId = config['current_version_id']?.toString();
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveReferrals() async {
    setState(() => _busy = true);
    try {
      await widget.auth.saveReferralSettings(
        enabled: _referralsEnabled,
        referrerTokens: int.tryParse(_referrerTokens.text) ?? 0,
        referredTokens: int.tryParse(_referredTokens.text) ?? 0,
        referrerFreeSpins: int.tryParse(_referrerSpins.text) ?? 0,
        referredFreeSpins: int.tryParse(_referredSpins.text) ?? 0,
      );
      await _refresh();
      if (mounted) _message('تم حفظ قواعد الإحالة.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _reviewReferral(Map<String, dynamic> row, String action) async {
    final ok = await _confirm(action == 'approve' ? 'اعتماد الإحالة وإصدار مكافآتها؟' : 'رفض الإحالة؟');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await widget.auth.reviewReferral(id: row['id'].toString(), action: action);
      await _refresh();
      if (mounted) _message(action == 'approve' ? 'تم اعتماد الإحالة.' : 'تم رفض الإحالة.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _createPlan() async {
    if (_planCode.text.trim().isEmpty || _planTitle.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.auth.saveSubscriptionPlan(
        id: _editingPlanId,
        code: _planCode.text.trim().toLowerCase(),
        title: _planTitle.text.trim(),
        description: '',
        durationDays: int.tryParse(_planDuration.text) ?? 30,
        tokenPrice: int.tryParse(_planPrice.text) ?? 0,
        freeSpins: int.tryParse(_planSpins.text) ?? 0,
        benefits: _planBenefits.text.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).take(30).toList(),
        isActive: _planActive,
        badgeKey: _planBadgeKey.text.trim().isEmpty ? 'member' : _planBadgeKey.text.trim(),
        badgeColor: _planBadgeColor.text.trim(),
        commentStyle: _planCommentStyle,
        discountPercent: int.tryParse(_planDiscount.text) ?? 0,
      );
      _editingPlanId = null;
      _planCode.clear();
      _planTitle.clear();
      _planBadgeKey.text = 'member';
      _planBadgeColor.text = '#7548E8';
      _planDiscount.text = '0';
      _planBenefits.clear();
      _planCommentStyle = 'highlight';\n      _planProfileFrame = 'none';\n      _planCommentFrame = 'standard';
      await _refresh();
      if (mounted) _message('تم إنشاء باقة الاشتراك.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  void _editPlan(Map<String, dynamic> plan) {
    setState(() {
      _editingPlanId = plan['id']?.toString();
      _planCode.text = plan['code']?.toString() ?? '';
      _planTitle.text = plan['title']?.toString() ?? '';
      _planDuration.text = plan['duration_days']?.toString() ?? '30';
      _planPrice.text = plan['token_price']?.toString() ?? '0';
      _planSpins.text = plan['free_spins']?.toString() ?? '0';
      _planBadgeKey.text = plan['badge_key']?.toString() ?? 'member';
      _planBadgeColor.text = plan['badge_color']?.toString() ?? '#7548E8';
      _planDiscount.text = plan['discount_percent']?.toString() ?? '0';
      final benefits = plan['benefits'];
      _planBenefits.text = benefits is List ? benefits.map((e) => e.toString()).join('\n') : '';
      _planCommentStyle = plan['comment_style']?.toString() ?? 'standard';\n      _planProfileFrame = plan['profile_frame_key']?.toString() ?? 'none';\n      _planCommentFrame = plan['comment_frame_key']?.toString() ?? 'standard';
      _planActive = plan['is_active'] == true;
    });
  }

  Future<void> _saveWheel() async {
    setState(() => _busy = true);
    try {
      await widget.auth.saveWheelSettings(
        enabled: _wheelEnabled,
        tokenCost: int.tryParse(_wheelCost.text) ?? 0,
        dailyFreeSpins: int.tryParse(_dailySpins.text) ?? 0,
        currentVersionId: _versionId,
      );
      await _refresh();
      if (mounted) _message('تم حفظ إعدادات العجلة.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _reviewClaim(Map<String, dynamic> row, String action) async {
    String? delivery;
    if (action == 'deliver') {
      delivery = await _deliveryReference();
      if (delivery == null || delivery.trim().length < 3) return;
    }
    final ok = await _confirm('تأكيد تحديث مطالبة الجائزة؟');
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await widget.auth.reviewPrizeClaim(id: row['id'].toString(), action: action, deliveryReference: delivery);
      await _refresh();
      if (mounted) _message('تم تحديث المطالبة.');
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<bool> _confirm(String title) async => await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('تأكيد')),
      ],
    ),
  ) ?? false;

  Future<String?> _deliveryReference() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('مرجع التسليم'),
        content: TextField(controller: controller, decoration: const InputDecoration(labelText: 'رقم إثبات التسليم')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('حفظ')),
        ],
      ),
    );
    controller.dispose();
    return value;
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الاقتصاد والمكافآت'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabs: const [
            Tab(text: 'الإحالات'),
            Tab(text: 'الاشتراكات'),
            Tab(text: 'عجلة الجوائز'),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              if (_error != null) Material(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!)),
              ),
              Expanded(child: TabBarView(controller: _tabs, children: [
                _referralsTab(),
                _subscriptionsTab(),
                _wheelTab(),
              ])),
            ]),
    );
  }

  Widget _referralsTab() => ListView(padding: const EdgeInsets.all(14), children: [
    Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('قواعد مكافآت الإحالة', style: TextStyle(fontWeight: FontWeight.w900)),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: _referralsEnabled, onChanged: _busy ? null : (v) => setState(() => _referralsEnabled = v), title: const Text('تفعيل البرنامج')),
      _numberField(_referrerTokens, 'توكنز الداعي'),
      _numberField(_referredTokens, 'توكنز المدعو'),
      _numberField(_referrerSpins, 'لفات الداعي'),
      _numberField(_referredSpins, 'لفات المدعو'),
      FilledButton(onPressed: _busy ? null : _saveReferrals, child: const Text('حفظ القواعد')),
    ]))),
    Text('سجل الإحالات • ${_referrals.length}', style: Theme.of(context).textTheme.titleMedium),
    ..._referrals.map((row) {
      final pending = row['status'] == 'pending';
      return Card(child: ListTile(
        title: Text('${row['referrer_name'] ?? 'الداعي'} ← ${row['referred_name'] ?? 'المدعو'}'),
        subtitle: Text('${row['referral_code'] ?? ''} • ${row['status'] ?? ''}'),
        trailing: pending ? Wrap(children: [
          IconButton(onPressed: _busy ? null : () => _reviewReferral(row, 'approve'), icon: const Icon(Icons.check_circle, color: Colors.green)),
          IconButton(onPressed: _busy ? null : () => _reviewReferral(row, 'reject'), icon: const Icon(Icons.cancel, color: Colors.red)),
        ]) : null,
      ));
    }),
  ]);

  Widget _subscriptionsTab() => ListView(padding: const EdgeInsets.all(14), children: [
    Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_editingPlanId == null ? 'إنشاء باقة جديدة' : 'تعديل الباقة المحددة', style: const TextStyle(fontWeight: FontWeight.w900)),
      TextField(controller: _planCode, decoration: const InputDecoration(labelText: 'رمز الباقة')),
      const SizedBox(height: 8),
      TextField(controller: _planTitle, decoration: const InputDecoration(labelText: 'اسم الباقة')),
      const SizedBox(height: 8),
      _numberField(_planDuration, 'المدة بالأيام'),
      _numberField(_planPrice, 'السعر بالتوكنز'),
      _numberField(_planSpins, 'اللفات المجانية'),
      TextField(controller: _planBadgeKey, decoration: const InputDecoration(labelText: 'مفتاح الشارة (مثلاً pro أو plus)')),
      TextField(controller: _planBadgeColor, decoration: const InputDecoration(labelText: 'لون الشارة HEX')),
      _numberField(_planDiscount, 'نسبة الخصم % (0 إلى 90)'),
      DropdownButtonFormField<String>(
        value: _planCommentStyle,
        decoration: const InputDecoration(labelText: 'أسلوب التعليق'),
        items: const [
          DropdownMenuItem(value: 'standard', child: Text('عادي')),
          DropdownMenuItem(value: 'highlight', child: Text('مميز')),
          DropdownMenuItem(value: 'premium_glow', child: Text('توهج فاخر')),
          DropdownMenuItem(value: 'royal', child: Text('ملكي')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _planCommentStyle = v ?? 'standard'),
      ),
      DropdownButtonFormField<String>(
        value: _planProfileFrame,
        decoration: const InputDecoration(labelText: 'إطار الصورة المميز'),
        items: const [
          DropdownMenuItem(value: 'none', child: Text('بدون إطار')),
          DropdownMenuItem(value: 'amethyst', child: Text('أميثيست ثلاثي الأبعاد')),
          DropdownMenuItem(value: 'royal', child: Text('ملكي ذهبي')),
          DropdownMenuItem(value: 'aurora', child: Text('أورورا متدرج')),
          DropdownMenuItem(value: 'gold', child: Text('ذهبي فاخر')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _planProfileFrame = v ?? 'none'),
      ),
      DropdownButtonFormField<String>(
        value: _planCommentFrame,
        decoration: const InputDecoration(labelText: 'إطار مربع التعليق'),
        items: const [
          DropdownMenuItem(value: 'standard', child: Text('كلاسيكي')),
          DropdownMenuItem(value: 'ornate', child: Text('مزخرف')),
          DropdownMenuItem(value: 'royal', child: Text('ملكي')),
          DropdownMenuItem(value: 'crystal', child: Text('كريستالي')),
          DropdownMenuItem(value: 'neon', child: Text('نيون راقٍ')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _planCommentFrame = v ?? 'standard'),
      ),
      TextField(controller: _planBenefits, minLines: 2, maxLines: 5,
        decoration: const InputDecoration(labelText: 'المزايا (ميزة في كل سطر)')),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: _planActive, onChanged: _busy ? null : (v) => setState(() => _planActive = v), title: const Text('نشر الباقة')),
      FilledButton(onPressed: _busy ? null : _createPlan, child: Text(_editingPlanId == null ? 'إنشاء الباقة' : 'حفظ التعديلات')),
      if (_editingPlanId != null) TextButton(onPressed: _busy ? null : () => setState(() { _editingPlanId = null; _planCode.clear(); _planTitle.clear(); }), child: const Text('إلغاء التعديل')),
    ]))),
    Text('الباقات الحالية • ${_plans.length}', style: Theme.of(context).textTheme.titleMedium),
    ..._plans.map((plan) => Card(child: ListTile(
      title: Text(plan['title']?.toString() ?? ''),
      subtitle: Text('${plan['token_price'] ?? '0'} توكنز • ${plan['duration_days'] ?? '—'} يوم'),
      trailing: Text(plan['is_active'] == true ? 'منشورة' : 'متوقفة'),
    ))),
  ]);

  Widget _wheelTab() => ListView(padding: const EdgeInsets.all(14), children: [
    Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('إعدادات العجلة', style: TextStyle(fontWeight: FontWeight.w900)),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: _wheelEnabled, onChanged: _busy ? null : (v) => setState(() => _wheelEnabled = v), title: const Text('تفعيل العجلة')),
      _numberField(_wheelCost, 'تكلفة اللفة بالتوكنز'),
      _numberField(_dailySpins, 'اللفات المجانية اليومية'),
      DropdownButtonFormField<String>(
        initialValue: _versions.any((v) => v['id']?.toString() == _versionId) ? _versionId : null,
        decoration: const InputDecoration(labelText: 'إصدار الاحتمالات'),
        items: _versions.map((v) => DropdownMenuItem(
          value: v['id'].toString(),
          child: Text('إصدار ${v['version_number']} • ${v['status']}'),
        )).toList(),
        onChanged: _busy ? null : (v) => setState(() => _versionId = v),
      ),
      const SizedBox(height: 10),
      FilledButton(onPressed: _busy ? null : _saveWheel, child: const Text('حفظ إعدادات العجلة')),
    ]))),
    Text('مطالبات الجوائز • ${_claims.length}', style: Theme.of(context).textTheme.titleMedium),
    ..._claims.map((claim) {
      final status = claim['status']?.toString() ?? '';
      final action = status == 'pending_review' ? 'approve' : status == 'approved' ? 'ready' : status == 'ready_for_delivery' ? 'deliver' : null;
      return Card(child: ListTile(
        title: Text(claim['prize_title']?.toString() ?? claim['claim_type']?.toString() ?? 'مطالبة جائزة'),
        subtitle: Text('${claim['user_name'] ?? claim['phone_e164'] ?? ''} • $status'),
        trailing: action == null ? null : IconButton(
          onPressed: _busy ? null : () => _reviewClaim(claim, action),
          icon: const Icon(Icons.arrow_forward_rounded),
        ),
      ));
    }),
  ]);

  Widget _numberField(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(controller: controller, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: label)),
  );
}
