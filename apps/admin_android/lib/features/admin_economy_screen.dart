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
  List<Map<String, dynamic>> _wheelSegments = [];
  List<Map<String, dynamic>> _wheelInventory = [];
  final _wheelVersionNotes = TextEditingController();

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
  String _planCommentStyle = 'highlight';
  String _planProfileFrame = 'none';
  String _planCommentFrame = 'standard';
  String? _editingPlanId;
  bool _planActive = false;

  final _wheelCost = TextEditingController(text: '0');
  final _dailySpins = TextEditingController(text: '0');
  bool _wheelEnabled = false;
  int _wheelReferenceSpins = 1000;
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
    _wheelVersionNotes.dispose();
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
        _wheelSegments = wheelData['segments'] is List ? (wheelData['segments'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
        _wheelInventory = wheelData['inventory'] is List ? (wheelData['inventory'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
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
    final code = _planCode.text.trim().toLowerCase();
    final title = _planTitle.text.trim();
    final duration = int.tryParse(_planDuration.text.trim());
    final price = int.tryParse(_planPrice.text.trim());
    final spins = int.tryParse(_planSpins.text.trim());
    final discount = int.tryParse(_planDiscount.text.trim());
    final badgeKey = _planBadgeKey.text.trim().isEmpty ? 'member' : _planBadgeKey.text.trim();
    final badgeColor = _planBadgeColor.text.trim();

    if (!RegExp(r'^[a-z0-9_-]{2,60}$').hasMatch(code)) {
      _message('رمز الباقة يجب أن يكون من حرفين إلى 60، بحروف إنجليزية صغيرة أو أرقام أو _ أو -.');
      return;
    }
    if (title.isEmpty || title.length > 120) {
      _message('أدخل اسم الباقة بحد أقصى 120 حرفاً.');
      return;
    }
    if (duration == null || duration < 1 || duration > 3650) {
      _message('المدة يجب أن تكون عدداً صحيحاً من 1 إلى 3650 يوماً.');
      return;
    }
    if (price == null || price < 0) {
      _message('السعر يجب أن يكون عدداً صحيحاً غير سالب.');
      return;
    }
    if (spins == null || spins < 0 || spins > 100) {
      _message('اللفات المجانية يجب أن تكون بين 0 و100.');
      return;
    }
    if (discount == null || discount < 0 || discount > 90) {
      _message('نسبة الخصم يجب أن تكون بين 0 و90.');
      return;
    }
    if (!RegExp(r'^[a-z0-9_-]{2,40}$').hasMatch(badgeKey)) {
      _message('مفتاح الشارة غير صالح؛ استخدم حروفاً إنجليزية صغيرة أو أرقاماً أو _ أو -.');
      return;
    }
    if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(badgeColor)) {
      _message('لون الشارة يجب أن يكون بصيغة HEX مثل #7548E8.');
      return;
    }

    setState(() => _busy = true);
    try {
      await widget.auth.saveSubscriptionPlan(
        id: _editingPlanId,
        code: code,
        title: title,
        description: '',
        durationDays: duration,
        tokenPrice: price,
        freeSpins: spins,
        benefits: _planBenefits.text
            .split('\\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .take(30)
            .toList(),
        isActive: _planActive,
        badgeKey: badgeKey,
        badgeColor: badgeColor,
        commentStyle: _planCommentStyle,
        discountPercent: discount,
        profileFrameKey: _planProfileFrame,
        commentFrameKey: _planCommentFrame,
      );
      _editingPlanId = null;
      _planCode.clear();
      _planTitle.clear();
      _planBadgeKey.text = 'member';
      _planBadgeColor.text = '#7548E8';
      _planDiscount.text = '0';
      _planBenefits.clear();
      _planCommentStyle = 'highlight';
      _planProfileFrame = 'none';
      _planCommentFrame = 'standard';
      await _refresh();
      if (mounted) _message('تم حفظ باقة الاشتراك.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
      _planCommentStyle = plan['comment_style']?.toString() ?? 'standard';
      _planProfileFrame = plan['profile_frame_key']?.toString() ?? 'none';
      _planCommentFrame = plan['comment_frame_key']?.toString() ?? 'standard';
      _planActive = plan['is_active'] == true;
    });
  }

  Future<void> _editWheelSegment([Map<String, dynamic>? existing]) async {
    final code = TextEditingController(text: existing?['code']?.toString() ?? '');
    final label = TextEditingController(text: existing?['label']?.toString() ?? '');
    final value = TextEditingController(text: (existing?['prizeValue'] ?? existing?['prize_value'] ?? '10').toString());
    final rawChance = existing?['probabilityBps'] ?? existing?['probability_bps'] ?? 1000;
    final chance = TextEditingController(text: ((int.tryParse(rawChance.toString()) ?? 0) / 100).toStringAsFixed(2));
    String type = (existing?['prizeType'] ?? existing?['prize_type'] ?? 'TOKENS').toString();
    String? inventoryId = (existing?['inventoryId'] ?? existing?['inventory_id'])?.toString();
    bool active = existing?['isActive'] == true || existing?['is_active'] == true || existing == null;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: Text(existing == null ? 'إضافة خانة للعجلة' : 'تعديل الخانة'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: code, decoration: const InputDecoration(labelText: 'رمز الخانة (إنجليزي)')),
          TextField(controller: label, decoration: const InputDecoration(labelText: 'اسم الجائزة')),
          DropdownButtonFormField<String>(
            value: type,
            decoration: const InputDecoration(labelText: 'نوع الجائزة'),
            items: const [
              DropdownMenuItem(value: 'TOKENS', child: Text('توكنز')),
              DropdownMenuItem(value: 'POINTS', child: Text('نقاط')),
              DropdownMenuItem(value: 'WALLET_CREDIT', child: Text('رصيد محفظة')),
              DropdownMenuItem(value: 'FREE_SPIN', child: Text('لفة مجانية')),
              DropdownMenuItem(value: 'NO_PRIZE', child: Text('حظ أوفر')),
              DropdownMenuItem(value: 'COUPON', child: Text('قسيمة')),
              DropdownMenuItem(value: 'SUBSCRIPTION', child: Text('اشتراك')),
              DropdownMenuItem(value: 'PHYSICAL', child: Text('جائزة عينية')),
            ],
            onChanged: (v) => update(() { type = v ?? 'TOKENS'; if (type == 'NO_PRIZE') value.text = '0'; }),
          ),
          if (type == 'PHYSICAL')
            DropdownButtonFormField<String>(
              value: _wheelInventory.any((row) => row['id']?.toString() == inventoryId) ? inventoryId : null,
              decoration: const InputDecoration(labelText: 'المخزون المرتبط'),
              items: _wheelInventory.where((row) => row['is_active'] == true).map((row) => DropdownMenuItem(
                value: row['id'].toString(), child: Text(row['title']?.toString() ?? 'جائزة'),
              )).toList(),
              onChanged: (v) => update(() => inventoryId = v),
            ),
          TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قيمة الجائزة (0 فقط لحظ أوفر)')),
          TextField(controller: chance, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'احتمال الظهور %')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => update(() => active = v), title: const Text('خانة فعالة')),
          const Text('مجموع احتمالات الخانات الفعالة يجب أن يساوي 100%.', style: TextStyle(fontSize: 11, color: Colors.grey)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final percent = double.tryParse(chance.text.replaceAll(',', '.'));
            final prize = int.tryParse(value.text);
            if (code.text.trim().length < 2 || label.text.trim().isEmpty || percent == null || percent < 0 || percent > 100 || prize == null || prize < 0) return;
            if (type == 'NO_PRIZE' && prize != 0) return;
            if (type != 'NO_PRIZE' && prize <= 0) return;
            if (type == 'PHYSICAL' && inventoryId == null) return;
            Navigator.pop(dialogContext, {
              'code': code.text.trim().toLowerCase(), 'label': label.text.trim(),
              'prizeType': type, 'prizeValue': prize,
              'probabilityBps': active ? (percent * 100).round() : 0,
              'isActive': active,
              if (type == 'PHYSICAL') 'inventoryId': inventoryId,
            });
          }, child: const Text('حفظ الخانة')),
        ],
      )),
    );
    code.dispose(); label.dispose(); value.dispose(); chance.dispose();
    if (result == null) return;
    setState(() {
      if (existing == null) {
        _wheelSegments = [..._wheelSegments, result];
      } else {
        final index = _wheelSegments.indexWhere((row) => row['code']?.toString() == existing['code']?.toString());
        if (index >= 0) _wheelSegments[index] = result;
      }
    });
  }

  Future<void> _createWheelVersion() async {
    if (_wheelSegments.length < 2) { _message('أضف خانتين على الأقل قبل إنشاء إصدار الاحتمالات.'); return; }
    final total = _wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0));
    if (total != 10000) { _message('مجموع احتمالات الخانات يجب أن يساوي 100%. المجموع الحالي ${(total / 100).toStringAsFixed(2)}%.'); return; }
    setState(() => _busy = true);
    try {
      final segments = _wheelSegments.map((row) => {
        'code': row['code'], 'label': row['label'],
        'prizeType': row['prizeType'] ?? row['prize_type'],
        'prizeValue': int.tryParse((row['prizeValue'] ?? row['prize_value'] ?? '0').toString()) ?? 0,
        'probabilityBps': int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0,
        'isActive': row['isActive'] ?? (row['is_active'] == true),
        if ((row['prizeType'] ?? row['prize_type']) == 'PHYSICAL') 'inventoryId': row['inventoryId'] ?? row['inventory_id'],
        if (row['image_url'] != null) 'imageUrl': row['image_url'],
      }).toList();
      final response = await widget.auth.createWheelVersion(
        segments: segments,
        notes: _wheelVersionNotes.text,
        publish: true,
        enabled: true,
        tokenCost: int.tryParse(_wheelCost.text) ?? 0,
        dailyFreeSpins: int.tryParse(_dailySpins.text) ?? 0,
      );
      final version = response['version'];
      final versionId = version is Map ? version['id']?.toString() : null;
      final savedSegments = _wheelSegments.map((row) => Map<String, dynamic>.from(row)).toList();
      await _refresh();
      if (mounted) {
        setState(() { _versionId = versionId; _wheelSegments = savedSegments; });
        _message('تم حفظ الخانات ونشر الإصدار الجديد وتفعيل العجلة للمستخدمين.');
      }
    } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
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

  Widget _membershipDesignPreview() {
    final theme = Theme.of(context);
    final profileColors = switch (_planProfileFrame) {
      'royal' => const [Color(0xFFFFD978), Color(0xFF9B6B22), Color(0xFFFFE7A8)],
      'aurora' => const [Color(0xFF21D4C2), Color(0xFF7548E8), Color(0xFFB7A1FF)],
      'gold' => const [Color(0xFFFFE6A0), Color(0xFFB57A20), Color(0xFFFFD36B)],
      'none' => [theme.colorScheme.outlineVariant, theme.colorScheme.outlineVariant],
      _ => const [Color(0xFFC9A7FF), Color(0xFF7548E8), Color(0xFF4A2B9A)],
    };
    final commentColors = switch (_planCommentFrame) {
      'royal' => const [Color(0xFFFFF0B7), Color(0xFFB87920), Color(0xFFFFD978), Color(0xFF70451A)],
      'crystal' => const [Color(0xFFE9FCFF), Color(0xFF79D7E8), Color(0xFFC9F4FF), Color(0xFF5C9EBC)],
      'neon' => const [Color(0xFF39205F), Color(0xFF9A75FF), Color(0xFF4A2B83), Color(0xFF21152F)],
      'ornate' => const [Color(0xFFFFF1C9), Color(0xFFD8A64E), Color(0xFFFFE6A0), Color(0xFF9B6B22)],
      _ => [theme.colorScheme.outlineVariant, theme.colorScheme.surface, theme.colorScheme.surface],
    };
    final commentColor = commentColors[1];
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 66, height: 66, padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: profileColors),
              border: Border.all(color: Colors.white.withValues(alpha: .82), width: 1.4),
              boxShadow: [
                BoxShadow(color: profileColors.last.withValues(alpha: .34), blurRadius: 18, spreadRadius: 1, offset: const Offset(0, 4)),
                BoxShadow(color: Colors.white.withValues(alpha: .34), blurRadius: 3, offset: const Offset(-1, -1)),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(shape: BoxShape.circle, color: theme.colorScheme.surface),
              child: CircleAvatar(backgroundColor: const Color(0xFF292342), child: const Icon(Icons.person_rounded, color: Colors.white)),
            ),
          ),
          const SizedBox(height: 5),
          const Text('إطار الصورة', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: commentColors),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: commentColor.withValues(alpha: .95), width: 1.8),
              boxShadow: [
                BoxShadow(color: commentColor.withValues(alpha: .30), blurRadius: 19, spreadRadius: 1, offset: const Offset(0, 5)),
                BoxShadow(color: Colors.white.withValues(alpha: .22), blurRadius: 3, offset: const Offset(-1, -1)),
                BoxShadow(color: Colors.black.withValues(alpha: .06), blurRadius: 4, offset: const Offset(0, 2)),
              ],
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('عضو HALAWIN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
              SizedBox(height: 4),
              Text('هذا مثال لشكل التعليق داخل الغرفة الصوتية.', style: TextStyle(fontSize: 10, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 5),
          const Text('إطار مربع التعليق', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ])),
      ]),
    );
  }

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
      _membershipDesignPreview(),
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
      const Divider(height: 24),
       DropdownButtonFormField<int>(
         initialValue: _wheelReferenceSpins,
         decoration: const InputDecoration(labelText: 'عدد اللفات المرجعي لحساب الظهور المتوقع'),
         items: const [
           DropdownMenuItem(value: 100, child: Text('100 لفة')),
           DropdownMenuItem(value: 1000, child: Text('1,000 لفة')),
           DropdownMenuItem(value: 10000, child: Text('10,000 لفة')),
           DropdownMenuItem(value: 100000, child: Text('100,000 لفة')),
         ],
         onChanged: _busy ? null : (value) => setState(() => _wheelReferenceSpins = value ?? 1000),
       ),
       const SizedBox(height: 8),
       Row(children: [
         const Expanded(child: Text('خانات الجوائز والاحتمالات', style: TextStyle(fontWeight: FontWeight.w900))),
         TextButton.icon(onPressed: _busy ? null : () => _editWheelSegment(), icon: const Icon(Icons.add_rounded), label: const Text('إضافة خانة')),
       ]),
       Text('مجموع الاحتمالات: ${(_wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0)) / 100).toStringAsFixed(2)}%', style: const TextStyle(fontSize: 12, color: Colors.grey)),
       ..._wheelSegments.map((segment) {
         final bps = int.tryParse((segment['probabilityBps'] ?? segment['probability_bps'] ?? '0').toString()) ?? 0;
         final title = (segment['label'] ?? '').toString();
         final code = (segment['code'] ?? '').toString();
         final type = (segment['prizeType'] ?? segment['prize_type'] ?? '').toString();
         final expected = (bps / 10000 * _wheelReferenceSpins).round();
         return Card(
           margin: const EdgeInsets.only(top: 7),
           child: ListTile(
             title: Text(title.isEmpty ? code : title, style: const TextStyle(fontWeight: FontWeight.w800)),
             subtitle: Text('${(bps / 100).toStringAsFixed(2)}% • تقريباً $expected مرة من كل $_wheelReferenceSpins لفة • $type'),
             trailing: Row(mainAxisSize: MainAxisSize.min, children: [
               IconButton(onPressed: _busy ? null : () => _editWheelSegment(segment), icon: const Icon(Icons.edit_outlined)),
               IconButton(onPressed: _busy ? null : () => setState(() => _wheelSegments.removeWhere((row) => row['code']?.toString() == code)), icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent)),
             ]),
           ),
         );
       }),
       TextField(controller: _wheelVersionNotes, decoration: const InputDecoration(labelText: 'ملاحظات إصدار الاحتمالات')),
       OutlinedButton.icon(onPressed: _busy ? null : _createWheelVersion, icon: const Icon(Icons.rule_folder_outlined), label: const Text('حفظ ونشر الخانات للمستخدمين')),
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
).hasMatch(code)) { _message('رمز الباقة يجب أن يكون من حرفين إلى 60، بحروف إنجليزية صغيرة أو أرقام أو _ أو -.'); return; }
    if (title.isEmpty || title.length > 120) { _message('أدخل اسم الباقة بحد أقصى 120 حرفاً.'); return; }
    if (duration == null || duration < 1 || duration > 3650) { _message('المدة يجب أن تكون عدداً صحيحاً من 1 إلى 3650 يوماً.'); return; }
    if (price == null || price < 0) { _message('السعر يجب أن يكون عدداً صحيحاً غير سالب.'); return; }
    if (spins == null || spins < 0 || spins > 100) { _message('اللفات المجانية يجب أن تكون بين 0 و100.'); return; }
    if (discount == null || discount < 0 || discount > 90) { _message('نسبة الخصم يجب أن تكون بين 0 و90.'); return; }
    if (!RegExp(r'^[a-z0-9_-]{2,40}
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
      _planCommentStyle = 'highlight';
      _planProfileFrame = 'none';
      _planCommentFrame = 'standard';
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
      _planCommentStyle = plan['comment_style']?.toString() ?? 'standard';
      _planProfileFrame = plan['profile_frame_key']?.toString() ?? 'none';
      _planCommentFrame = plan['comment_frame_key']?.toString() ?? 'standard';
      _planActive = plan['is_active'] == true;
    });
  }

  Future<void> _editWheelSegment([Map<String, dynamic>? existing]) async {
    final code = TextEditingController(text: existing?['code']?.toString() ?? '');
    final label = TextEditingController(text: existing?['label']?.toString() ?? '');
    final value = TextEditingController(text: (existing?['prizeValue'] ?? existing?['prize_value'] ?? '10').toString());
    final rawChance = existing?['probabilityBps'] ?? existing?['probability_bps'] ?? 1000;
    final chance = TextEditingController(text: ((int.tryParse(rawChance.toString()) ?? 0) / 100).toStringAsFixed(2));
    String type = (existing?['prizeType'] ?? existing?['prize_type'] ?? 'TOKENS').toString();
    String? inventoryId = (existing?['inventoryId'] ?? existing?['inventory_id'])?.toString();
    bool active = existing?['isActive'] == true || existing?['is_active'] == true || existing == null;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: Text(existing == null ? 'إضافة خانة للعجلة' : 'تعديل الخانة'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: code, decoration: const InputDecoration(labelText: 'رمز الخانة (إنجليزي)')),
          TextField(controller: label, decoration: const InputDecoration(labelText: 'اسم الجائزة')),
          DropdownButtonFormField<String>(
            value: type,
            decoration: const InputDecoration(labelText: 'نوع الجائزة'),
            items: const [
              DropdownMenuItem(value: 'TOKENS', child: Text('توكنز')),
              DropdownMenuItem(value: 'POINTS', child: Text('نقاط')),
              DropdownMenuItem(value: 'WALLET_CREDIT', child: Text('رصيد محفظة')),
              DropdownMenuItem(value: 'FREE_SPIN', child: Text('لفة مجانية')),
              DropdownMenuItem(value: 'NO_PRIZE', child: Text('حظ أوفر')),
              DropdownMenuItem(value: 'COUPON', child: Text('قسيمة')),
              DropdownMenuItem(value: 'SUBSCRIPTION', child: Text('اشتراك')),
              DropdownMenuItem(value: 'PHYSICAL', child: Text('جائزة عينية')),
            ],
            onChanged: (v) => update(() { type = v ?? 'TOKENS'; if (type == 'NO_PRIZE') value.text = '0'; }),
          ),
          if (type == 'PHYSICAL')
            DropdownButtonFormField<String>(
              value: _wheelInventory.any((row) => row['id']?.toString() == inventoryId) ? inventoryId : null,
              decoration: const InputDecoration(labelText: 'المخزون المرتبط'),
              items: _wheelInventory.where((row) => row['is_active'] == true).map((row) => DropdownMenuItem(
                value: row['id'].toString(), child: Text(row['title']?.toString() ?? 'جائزة'),
              )).toList(),
              onChanged: (v) => update(() => inventoryId = v),
            ),
          TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قيمة الجائزة (0 فقط لحظ أوفر)')),
          TextField(controller: chance, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'احتمال الظهور %')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => update(() => active = v), title: const Text('خانة فعالة')),
          const Text('مجموع احتمالات الخانات الفعالة يجب أن يساوي 100%.', style: TextStyle(fontSize: 11, color: Colors.grey)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final percent = double.tryParse(chance.text.replaceAll(',', '.'));
            final prize = int.tryParse(value.text);
            if (code.text.trim().length < 2 || label.text.trim().isEmpty || percent == null || percent < 0 || percent > 100 || prize == null || prize < 0) return;
            if (type == 'NO_PRIZE' && prize != 0) return;
            if (type != 'NO_PRIZE' && prize <= 0) return;
            if (type == 'PHYSICAL' && inventoryId == null) return;
            Navigator.pop(dialogContext, {
              'code': code.text.trim().toLowerCase(), 'label': label.text.trim(),
              'prizeType': type, 'prizeValue': prize,
              'probabilityBps': active ? (percent * 100).round() : 0,
              'isActive': active,
              if (type == 'PHYSICAL') 'inventoryId': inventoryId,
            });
          }, child: const Text('حفظ الخانة')),
        ],
      )),
    );
    code.dispose(); label.dispose(); value.dispose(); chance.dispose();
    if (result == null) return;
    setState(() {
      if (existing == null) {
        _wheelSegments = [..._wheelSegments, result];
      } else {
        final index = _wheelSegments.indexWhere((row) => row['code']?.toString() == existing['code']?.toString());
        if (index >= 0) _wheelSegments[index] = result;
      }
    });
  }

  Future<void> _createWheelVersion() async {
    if (_wheelSegments.length < 2) { _message('أضف خانتين على الأقل قبل إنشاء إصدار الاحتمالات.'); return; }
    final total = _wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0));
    if (total != 10000) { _message('مجموع احتمالات الخانات يجب أن يساوي 100%. المجموع الحالي ${(total / 100).toStringAsFixed(2)}%.'); return; }
    setState(() => _busy = true);
    try {
      final segments = _wheelSegments.map((row) => {
        'code': row['code'], 'label': row['label'],
        'prizeType': row['prizeType'] ?? row['prize_type'],
        'prizeValue': int.tryParse((row['prizeValue'] ?? row['prize_value'] ?? '0').toString()) ?? 0,
        'probabilityBps': int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0,
        'isActive': row['isActive'] ?? (row['is_active'] == true),
        if ((row['prizeType'] ?? row['prize_type']) == 'PHYSICAL') 'inventoryId': row['inventoryId'] ?? row['inventory_id'],
        if (row['image_url'] != null) 'imageUrl': row['image_url'],
      }).toList();
      final response = await widget.auth.createWheelVersion(
        segments: segments,
        notes: _wheelVersionNotes.text,
        publish: true,
        enabled: true,
        tokenCost: int.tryParse(_wheelCost.text) ?? 0,
        dailyFreeSpins: int.tryParse(_dailySpins.text) ?? 0,
      );
      final version = response['version'];
      final versionId = version is Map ? version['id']?.toString() : null;
      final savedSegments = _wheelSegments.map((row) => Map<String, dynamic>.from(row)).toList();
      await _refresh();
      if (mounted) {
        setState(() { _versionId = versionId; _wheelSegments = savedSegments; });
        _message('تم حفظ الخانات ونشر الإصدار الجديد وتفعيل العجلة للمستخدمين.');
      }
    } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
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

  Widget _membershipDesignPreview() {
    final theme = Theme.of(context);
    final profileColors = switch (_planProfileFrame) {
      'royal' => const [Color(0xFFFFD978), Color(0xFF9B6B22), Color(0xFFFFE7A8)],
      'aurora' => const [Color(0xFF21D4C2), Color(0xFF7548E8), Color(0xFFB7A1FF)],
      'gold' => const [Color(0xFFFFE6A0), Color(0xFFB57A20), Color(0xFFFFD36B)],
      'none' => [theme.colorScheme.outlineVariant, theme.colorScheme.outlineVariant],
      _ => const [Color(0xFFC9A7FF), Color(0xFF7548E8), Color(0xFF4A2B9A)],
    };
    final commentColors = switch (_planCommentFrame) {
      'royal' => const [Color(0xFFFFF0B7), Color(0xFFB87920), Color(0xFFFFD978), Color(0xFF70451A)],
      'crystal' => const [Color(0xFFE9FCFF), Color(0xFF79D7E8), Color(0xFFC9F4FF), Color(0xFF5C9EBC)],
      'neon' => const [Color(0xFF39205F), Color(0xFF9A75FF), Color(0xFF4A2B83), Color(0xFF21152F)],
      'ornate' => const [Color(0xFFFFF1C9), Color(0xFFD8A64E), Color(0xFFFFE6A0), Color(0xFF9B6B22)],
      _ => [theme.colorScheme.outlineVariant, theme.colorScheme.surface, theme.colorScheme.surface],
    };
    final commentColor = commentColors[1];
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 66, height: 66, padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: profileColors),
              border: Border.all(color: Colors.white.withValues(alpha: .82), width: 1.4),
              boxShadow: [
                BoxShadow(color: profileColors.last.withValues(alpha: .34), blurRadius: 18, spreadRadius: 1, offset: const Offset(0, 4)),
                BoxShadow(color: Colors.white.withValues(alpha: .34), blurRadius: 3, offset: const Offset(-1, -1)),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(shape: BoxShape.circle, color: theme.colorScheme.surface),
              child: CircleAvatar(backgroundColor: const Color(0xFF292342), child: const Icon(Icons.person_rounded, color: Colors.white)),
            ),
          ),
          const SizedBox(height: 5),
          const Text('إطار الصورة', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: commentColors),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: commentColor.withValues(alpha: .95), width: 1.8),
              boxShadow: [
                BoxShadow(color: commentColor.withValues(alpha: .30), blurRadius: 19, spreadRadius: 1, offset: const Offset(0, 5)),
                BoxShadow(color: Colors.white.withValues(alpha: .22), blurRadius: 3, offset: const Offset(-1, -1)),
                BoxShadow(color: Colors.black.withValues(alpha: .06), blurRadius: 4, offset: const Offset(0, 2)),
              ],
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('عضو HALAWIN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
              SizedBox(height: 4),
              Text('هذا مثال لشكل التعليق داخل الغرفة الصوتية.', style: TextStyle(fontSize: 10, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 5),
          const Text('إطار مربع التعليق', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ])),
      ]),
    );
  }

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
      _membershipDesignPreview(),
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
      const Divider(height: 24),
       DropdownButtonFormField<int>(
         initialValue: _wheelReferenceSpins,
         decoration: const InputDecoration(labelText: 'عدد اللفات المرجعي لحساب الظهور المتوقع'),
         items: const [
           DropdownMenuItem(value: 100, child: Text('100 لفة')),
           DropdownMenuItem(value: 1000, child: Text('1,000 لفة')),
           DropdownMenuItem(value: 10000, child: Text('10,000 لفة')),
           DropdownMenuItem(value: 100000, child: Text('100,000 لفة')),
         ],
         onChanged: _busy ? null : (value) => setState(() => _wheelReferenceSpins = value ?? 1000),
       ),
       const SizedBox(height: 8),
       Row(children: [
         const Expanded(child: Text('خانات الجوائز والاحتمالات', style: TextStyle(fontWeight: FontWeight.w900))),
         TextButton.icon(onPressed: _busy ? null : () => _editWheelSegment(), icon: const Icon(Icons.add_rounded), label: const Text('إضافة خانة')),
       ]),
       Text('مجموع الاحتمالات: ${(_wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0)) / 100).toStringAsFixed(2)}%', style: const TextStyle(fontSize: 12, color: Colors.grey)),
       ..._wheelSegments.map((segment) {
         final bps = int.tryParse((segment['probabilityBps'] ?? segment['probability_bps'] ?? '0').toString()) ?? 0;
         final title = (segment['label'] ?? '').toString();
         final code = (segment['code'] ?? '').toString();
         final type = (segment['prizeType'] ?? segment['prize_type'] ?? '').toString();
         final expected = (bps / 10000 * _wheelReferenceSpins).round();
         return Card(
           margin: const EdgeInsets.only(top: 7),
           child: ListTile(
             title: Text(title.isEmpty ? code : title, style: const TextStyle(fontWeight: FontWeight.w800)),
             subtitle: Text('${(bps / 100).toStringAsFixed(2)}% • تقريباً $expected مرة من كل $_wheelReferenceSpins لفة • $type'),
             trailing: Row(mainAxisSize: MainAxisSize.min, children: [
               IconButton(onPressed: _busy ? null : () => _editWheelSegment(segment), icon: const Icon(Icons.edit_outlined)),
               IconButton(onPressed: _busy ? null : () => setState(() => _wheelSegments.removeWhere((row) => row['code']?.toString() == code)), icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent)),
             ]),
           ),
         );
       }),
       TextField(controller: _wheelVersionNotes, decoration: const InputDecoration(labelText: 'ملاحظات إصدار الاحتمالات')),
       OutlinedButton.icon(onPressed: _busy ? null : _createWheelVersion, icon: const Icon(Icons.rule_folder_outlined), label: const Text('حفظ ونشر الخانات للمستخدمين')),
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
).hasMatch(badgeKey)) { _message('مفتاح الشارة غير صالح؛ استخدم حروفاً إنجليزية صغيرة أو أرقاماً أو _ أو -.'); return; }
    if (!RegExp(r'^#[0-9A-Fa-f]{6}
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
      _planCommentStyle = 'highlight';
      _planProfileFrame = 'none';
      _planCommentFrame = 'standard';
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
      _planCommentStyle = plan['comment_style']?.toString() ?? 'standard';
      _planProfileFrame = plan['profile_frame_key']?.toString() ?? 'none';
      _planCommentFrame = plan['comment_frame_key']?.toString() ?? 'standard';
      _planActive = plan['is_active'] == true;
    });
  }

  Future<void> _editWheelSegment([Map<String, dynamic>? existing]) async {
    final code = TextEditingController(text: existing?['code']?.toString() ?? '');
    final label = TextEditingController(text: existing?['label']?.toString() ?? '');
    final value = TextEditingController(text: (existing?['prizeValue'] ?? existing?['prize_value'] ?? '10').toString());
    final rawChance = existing?['probabilityBps'] ?? existing?['probability_bps'] ?? 1000;
    final chance = TextEditingController(text: ((int.tryParse(rawChance.toString()) ?? 0) / 100).toStringAsFixed(2));
    String type = (existing?['prizeType'] ?? existing?['prize_type'] ?? 'TOKENS').toString();
    String? inventoryId = (existing?['inventoryId'] ?? existing?['inventory_id'])?.toString();
    bool active = existing?['isActive'] == true || existing?['is_active'] == true || existing == null;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: Text(existing == null ? 'إضافة خانة للعجلة' : 'تعديل الخانة'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: code, decoration: const InputDecoration(labelText: 'رمز الخانة (إنجليزي)')),
          TextField(controller: label, decoration: const InputDecoration(labelText: 'اسم الجائزة')),
          DropdownButtonFormField<String>(
            value: type,
            decoration: const InputDecoration(labelText: 'نوع الجائزة'),
            items: const [
              DropdownMenuItem(value: 'TOKENS', child: Text('توكنز')),
              DropdownMenuItem(value: 'POINTS', child: Text('نقاط')),
              DropdownMenuItem(value: 'WALLET_CREDIT', child: Text('رصيد محفظة')),
              DropdownMenuItem(value: 'FREE_SPIN', child: Text('لفة مجانية')),
              DropdownMenuItem(value: 'NO_PRIZE', child: Text('حظ أوفر')),
              DropdownMenuItem(value: 'COUPON', child: Text('قسيمة')),
              DropdownMenuItem(value: 'SUBSCRIPTION', child: Text('اشتراك')),
              DropdownMenuItem(value: 'PHYSICAL', child: Text('جائزة عينية')),
            ],
            onChanged: (v) => update(() { type = v ?? 'TOKENS'; if (type == 'NO_PRIZE') value.text = '0'; }),
          ),
          if (type == 'PHYSICAL')
            DropdownButtonFormField<String>(
              value: _wheelInventory.any((row) => row['id']?.toString() == inventoryId) ? inventoryId : null,
              decoration: const InputDecoration(labelText: 'المخزون المرتبط'),
              items: _wheelInventory.where((row) => row['is_active'] == true).map((row) => DropdownMenuItem(
                value: row['id'].toString(), child: Text(row['title']?.toString() ?? 'جائزة'),
              )).toList(),
              onChanged: (v) => update(() => inventoryId = v),
            ),
          TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قيمة الجائزة (0 فقط لحظ أوفر)')),
          TextField(controller: chance, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'احتمال الظهور %')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => update(() => active = v), title: const Text('خانة فعالة')),
          const Text('مجموع احتمالات الخانات الفعالة يجب أن يساوي 100%.', style: TextStyle(fontSize: 11, color: Colors.grey)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final percent = double.tryParse(chance.text.replaceAll(',', '.'));
            final prize = int.tryParse(value.text);
            if (code.text.trim().length < 2 || label.text.trim().isEmpty || percent == null || percent < 0 || percent > 100 || prize == null || prize < 0) return;
            if (type == 'NO_PRIZE' && prize != 0) return;
            if (type != 'NO_PRIZE' && prize <= 0) return;
            if (type == 'PHYSICAL' && inventoryId == null) return;
            Navigator.pop(dialogContext, {
              'code': code.text.trim().toLowerCase(), 'label': label.text.trim(),
              'prizeType': type, 'prizeValue': prize,
              'probabilityBps': active ? (percent * 100).round() : 0,
              'isActive': active,
              if (type == 'PHYSICAL') 'inventoryId': inventoryId,
            });
          }, child: const Text('حفظ الخانة')),
        ],
      )),
    );
    code.dispose(); label.dispose(); value.dispose(); chance.dispose();
    if (result == null) return;
    setState(() {
      if (existing == null) {
        _wheelSegments = [..._wheelSegments, result];
      } else {
        final index = _wheelSegments.indexWhere((row) => row['code']?.toString() == existing['code']?.toString());
        if (index >= 0) _wheelSegments[index] = result;
      }
    });
  }

  Future<void> _createWheelVersion() async {
    if (_wheelSegments.length < 2) { _message('أضف خانتين على الأقل قبل إنشاء إصدار الاحتمالات.'); return; }
    final total = _wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0));
    if (total != 10000) { _message('مجموع احتمالات الخانات يجب أن يساوي 100%. المجموع الحالي ${(total / 100).toStringAsFixed(2)}%.'); return; }
    setState(() => _busy = true);
    try {
      final segments = _wheelSegments.map((row) => {
        'code': row['code'], 'label': row['label'],
        'prizeType': row['prizeType'] ?? row['prize_type'],
        'prizeValue': int.tryParse((row['prizeValue'] ?? row['prize_value'] ?? '0').toString()) ?? 0,
        'probabilityBps': int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0,
        'isActive': row['isActive'] ?? (row['is_active'] == true),
        if ((row['prizeType'] ?? row['prize_type']) == 'PHYSICAL') 'inventoryId': row['inventoryId'] ?? row['inventory_id'],
        if (row['image_url'] != null) 'imageUrl': row['image_url'],
      }).toList();
      final response = await widget.auth.createWheelVersion(
        segments: segments,
        notes: _wheelVersionNotes.text,
        publish: true,
        enabled: true,
        tokenCost: int.tryParse(_wheelCost.text) ?? 0,
        dailyFreeSpins: int.tryParse(_dailySpins.text) ?? 0,
      );
      final version = response['version'];
      final versionId = version is Map ? version['id']?.toString() : null;
      final savedSegments = _wheelSegments.map((row) => Map<String, dynamic>.from(row)).toList();
      await _refresh();
      if (mounted) {
        setState(() { _versionId = versionId; _wheelSegments = savedSegments; });
        _message('تم حفظ الخانات ونشر الإصدار الجديد وتفعيل العجلة للمستخدمين.');
      }
    } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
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

  Widget _membershipDesignPreview() {
    final theme = Theme.of(context);
    final profileColors = switch (_planProfileFrame) {
      'royal' => const [Color(0xFFFFD978), Color(0xFF9B6B22), Color(0xFFFFE7A8)],
      'aurora' => const [Color(0xFF21D4C2), Color(0xFF7548E8), Color(0xFFB7A1FF)],
      'gold' => const [Color(0xFFFFE6A0), Color(0xFFB57A20), Color(0xFFFFD36B)],
      'none' => [theme.colorScheme.outlineVariant, theme.colorScheme.outlineVariant],
      _ => const [Color(0xFFC9A7FF), Color(0xFF7548E8), Color(0xFF4A2B9A)],
    };
    final commentColors = switch (_planCommentFrame) {
      'royal' => const [Color(0xFFFFF0B7), Color(0xFFB87920), Color(0xFFFFD978), Color(0xFF70451A)],
      'crystal' => const [Color(0xFFE9FCFF), Color(0xFF79D7E8), Color(0xFFC9F4FF), Color(0xFF5C9EBC)],
      'neon' => const [Color(0xFF39205F), Color(0xFF9A75FF), Color(0xFF4A2B83), Color(0xFF21152F)],
      'ornate' => const [Color(0xFFFFF1C9), Color(0xFFD8A64E), Color(0xFFFFE6A0), Color(0xFF9B6B22)],
      _ => [theme.colorScheme.outlineVariant, theme.colorScheme.surface, theme.colorScheme.surface],
    };
    final commentColor = commentColors[1];
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 66, height: 66, padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: profileColors),
              border: Border.all(color: Colors.white.withValues(alpha: .82), width: 1.4),
              boxShadow: [
                BoxShadow(color: profileColors.last.withValues(alpha: .34), blurRadius: 18, spreadRadius: 1, offset: const Offset(0, 4)),
                BoxShadow(color: Colors.white.withValues(alpha: .34), blurRadius: 3, offset: const Offset(-1, -1)),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(shape: BoxShape.circle, color: theme.colorScheme.surface),
              child: CircleAvatar(backgroundColor: const Color(0xFF292342), child: const Icon(Icons.person_rounded, color: Colors.white)),
            ),
          ),
          const SizedBox(height: 5),
          const Text('إطار الصورة', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: commentColors),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: commentColor.withValues(alpha: .95), width: 1.8),
              boxShadow: [
                BoxShadow(color: commentColor.withValues(alpha: .30), blurRadius: 19, spreadRadius: 1, offset: const Offset(0, 5)),
                BoxShadow(color: Colors.white.withValues(alpha: .22), blurRadius: 3, offset: const Offset(-1, -1)),
                BoxShadow(color: Colors.black.withValues(alpha: .06), blurRadius: 4, offset: const Offset(0, 2)),
              ],
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('عضو HALAWIN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
              SizedBox(height: 4),
              Text('هذا مثال لشكل التعليق داخل الغرفة الصوتية.', style: TextStyle(fontSize: 10, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 5),
          const Text('إطار مربع التعليق', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ])),
      ]),
    );
  }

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
      _membershipDesignPreview(),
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
      const Divider(height: 24),
       DropdownButtonFormField<int>(
         initialValue: _wheelReferenceSpins,
         decoration: const InputDecoration(labelText: 'عدد اللفات المرجعي لحساب الظهور المتوقع'),
         items: const [
           DropdownMenuItem(value: 100, child: Text('100 لفة')),
           DropdownMenuItem(value: 1000, child: Text('1,000 لفة')),
           DropdownMenuItem(value: 10000, child: Text('10,000 لفة')),
           DropdownMenuItem(value: 100000, child: Text('100,000 لفة')),
         ],
         onChanged: _busy ? null : (value) => setState(() => _wheelReferenceSpins = value ?? 1000),
       ),
       const SizedBox(height: 8),
       Row(children: [
         const Expanded(child: Text('خانات الجوائز والاحتمالات', style: TextStyle(fontWeight: FontWeight.w900))),
         TextButton.icon(onPressed: _busy ? null : () => _editWheelSegment(), icon: const Icon(Icons.add_rounded), label: const Text('إضافة خانة')),
       ]),
       Text('مجموع الاحتمالات: ${(_wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0)) / 100).toStringAsFixed(2)}%', style: const TextStyle(fontSize: 12, color: Colors.grey)),
       ..._wheelSegments.map((segment) {
         final bps = int.tryParse((segment['probabilityBps'] ?? segment['probability_bps'] ?? '0').toString()) ?? 0;
         final title = (segment['label'] ?? '').toString();
         final code = (segment['code'] ?? '').toString();
         final type = (segment['prizeType'] ?? segment['prize_type'] ?? '').toString();
         final expected = (bps / 10000 * _wheelReferenceSpins).round();
         return Card(
           margin: const EdgeInsets.only(top: 7),
           child: ListTile(
             title: Text(title.isEmpty ? code : title, style: const TextStyle(fontWeight: FontWeight.w800)),
             subtitle: Text('${(bps / 100).toStringAsFixed(2)}% • تقريباً $expected مرة من كل $_wheelReferenceSpins لفة • $type'),
             trailing: Row(mainAxisSize: MainAxisSize.min, children: [
               IconButton(onPressed: _busy ? null : () => _editWheelSegment(segment), icon: const Icon(Icons.edit_outlined)),
               IconButton(onPressed: _busy ? null : () => setState(() => _wheelSegments.removeWhere((row) => row['code']?.toString() == code)), icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent)),
             ]),
           ),
         );
       }),
       TextField(controller: _wheelVersionNotes, decoration: const InputDecoration(labelText: 'ملاحظات إصدار الاحتمالات')),
       OutlinedButton.icon(onPressed: _busy ? null : _createWheelVersion, icon: const Icon(Icons.rule_folder_outlined), label: const Text('حفظ ونشر الخانات للمستخدمين')),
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
).hasMatch(badgeColor)) { _message('لون الشارة يجب أن يكون بصيغة HEX مثل #7548E8.'); return; }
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
      _planCommentStyle = 'highlight';
      _planProfileFrame = 'none';
      _planCommentFrame = 'standard';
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
      _planCommentStyle = plan['comment_style']?.toString() ?? 'standard';
      _planProfileFrame = plan['profile_frame_key']?.toString() ?? 'none';
      _planCommentFrame = plan['comment_frame_key']?.toString() ?? 'standard';
      _planActive = plan['is_active'] == true;
    });
  }

  Future<void> _editWheelSegment([Map<String, dynamic>? existing]) async {
    final code = TextEditingController(text: existing?['code']?.toString() ?? '');
    final label = TextEditingController(text: existing?['label']?.toString() ?? '');
    final value = TextEditingController(text: (existing?['prizeValue'] ?? existing?['prize_value'] ?? '10').toString());
    final rawChance = existing?['probabilityBps'] ?? existing?['probability_bps'] ?? 1000;
    final chance = TextEditingController(text: ((int.tryParse(rawChance.toString()) ?? 0) / 100).toStringAsFixed(2));
    String type = (existing?['prizeType'] ?? existing?['prize_type'] ?? 'TOKENS').toString();
    String? inventoryId = (existing?['inventoryId'] ?? existing?['inventory_id'])?.toString();
    bool active = existing?['isActive'] == true || existing?['is_active'] == true || existing == null;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: Text(existing == null ? 'إضافة خانة للعجلة' : 'تعديل الخانة'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: code, decoration: const InputDecoration(labelText: 'رمز الخانة (إنجليزي)')),
          TextField(controller: label, decoration: const InputDecoration(labelText: 'اسم الجائزة')),
          DropdownButtonFormField<String>(
            value: type,
            decoration: const InputDecoration(labelText: 'نوع الجائزة'),
            items: const [
              DropdownMenuItem(value: 'TOKENS', child: Text('توكنز')),
              DropdownMenuItem(value: 'POINTS', child: Text('نقاط')),
              DropdownMenuItem(value: 'WALLET_CREDIT', child: Text('رصيد محفظة')),
              DropdownMenuItem(value: 'FREE_SPIN', child: Text('لفة مجانية')),
              DropdownMenuItem(value: 'NO_PRIZE', child: Text('حظ أوفر')),
              DropdownMenuItem(value: 'COUPON', child: Text('قسيمة')),
              DropdownMenuItem(value: 'SUBSCRIPTION', child: Text('اشتراك')),
              DropdownMenuItem(value: 'PHYSICAL', child: Text('جائزة عينية')),
            ],
            onChanged: (v) => update(() { type = v ?? 'TOKENS'; if (type == 'NO_PRIZE') value.text = '0'; }),
          ),
          if (type == 'PHYSICAL')
            DropdownButtonFormField<String>(
              value: _wheelInventory.any((row) => row['id']?.toString() == inventoryId) ? inventoryId : null,
              decoration: const InputDecoration(labelText: 'المخزون المرتبط'),
              items: _wheelInventory.where((row) => row['is_active'] == true).map((row) => DropdownMenuItem(
                value: row['id'].toString(), child: Text(row['title']?.toString() ?? 'جائزة'),
              )).toList(),
              onChanged: (v) => update(() => inventoryId = v),
            ),
          TextField(controller: value, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'قيمة الجائزة (0 فقط لحظ أوفر)')),
          TextField(controller: chance, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'احتمال الظهور %')),
          SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => update(() => active = v), title: const Text('خانة فعالة')),
          const Text('مجموع احتمالات الخانات الفعالة يجب أن يساوي 100%.', style: TextStyle(fontSize: 11, color: Colors.grey)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () {
            final percent = double.tryParse(chance.text.replaceAll(',', '.'));
            final prize = int.tryParse(value.text);
            if (code.text.trim().length < 2 || label.text.trim().isEmpty || percent == null || percent < 0 || percent > 100 || prize == null || prize < 0) return;
            if (type == 'NO_PRIZE' && prize != 0) return;
            if (type != 'NO_PRIZE' && prize <= 0) return;
            if (type == 'PHYSICAL' && inventoryId == null) return;
            Navigator.pop(dialogContext, {
              'code': code.text.trim().toLowerCase(), 'label': label.text.trim(),
              'prizeType': type, 'prizeValue': prize,
              'probabilityBps': active ? (percent * 100).round() : 0,
              'isActive': active,
              if (type == 'PHYSICAL') 'inventoryId': inventoryId,
            });
          }, child: const Text('حفظ الخانة')),
        ],
      )),
    );
    code.dispose(); label.dispose(); value.dispose(); chance.dispose();
    if (result == null) return;
    setState(() {
      if (existing == null) {
        _wheelSegments = [..._wheelSegments, result];
      } else {
        final index = _wheelSegments.indexWhere((row) => row['code']?.toString() == existing['code']?.toString());
        if (index >= 0) _wheelSegments[index] = result;
      }
    });
  }

  Future<void> _createWheelVersion() async {
    if (_wheelSegments.length < 2) { _message('أضف خانتين على الأقل قبل إنشاء إصدار الاحتمالات.'); return; }
    final total = _wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0));
    if (total != 10000) { _message('مجموع احتمالات الخانات يجب أن يساوي 100%. المجموع الحالي ${(total / 100).toStringAsFixed(2)}%.'); return; }
    setState(() => _busy = true);
    try {
      final segments = _wheelSegments.map((row) => {
        'code': row['code'], 'label': row['label'],
        'prizeType': row['prizeType'] ?? row['prize_type'],
        'prizeValue': int.tryParse((row['prizeValue'] ?? row['prize_value'] ?? '0').toString()) ?? 0,
        'probabilityBps': int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0,
        'isActive': row['isActive'] ?? (row['is_active'] == true),
        if ((row['prizeType'] ?? row['prize_type']) == 'PHYSICAL') 'inventoryId': row['inventoryId'] ?? row['inventory_id'],
        if (row['image_url'] != null) 'imageUrl': row['image_url'],
      }).toList();
      final response = await widget.auth.createWheelVersion(
        segments: segments,
        notes: _wheelVersionNotes.text,
        publish: true,
        enabled: true,
        tokenCost: int.tryParse(_wheelCost.text) ?? 0,
        dailyFreeSpins: int.tryParse(_dailySpins.text) ?? 0,
      );
      final version = response['version'];
      final versionId = version is Map ? version['id']?.toString() : null;
      final savedSegments = _wheelSegments.map((row) => Map<String, dynamic>.from(row)).toList();
      await _refresh();
      if (mounted) {
        setState(() { _versionId = versionId; _wheelSegments = savedSegments; });
        _message('تم حفظ الخانات ونشر الإصدار الجديد وتفعيل العجلة للمستخدمين.');
      }
    } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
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

  Widget _membershipDesignPreview() {
    final theme = Theme.of(context);
    final profileColors = switch (_planProfileFrame) {
      'royal' => const [Color(0xFFFFD978), Color(0xFF9B6B22), Color(0xFFFFE7A8)],
      'aurora' => const [Color(0xFF21D4C2), Color(0xFF7548E8), Color(0xFFB7A1FF)],
      'gold' => const [Color(0xFFFFE6A0), Color(0xFFB57A20), Color(0xFFFFD36B)],
      'none' => [theme.colorScheme.outlineVariant, theme.colorScheme.outlineVariant],
      _ => const [Color(0xFFC9A7FF), Color(0xFF7548E8), Color(0xFF4A2B9A)],
    };
    final commentColors = switch (_planCommentFrame) {
      'royal' => const [Color(0xFFFFF0B7), Color(0xFFB87920), Color(0xFFFFD978), Color(0xFF70451A)],
      'crystal' => const [Color(0xFFE9FCFF), Color(0xFF79D7E8), Color(0xFFC9F4FF), Color(0xFF5C9EBC)],
      'neon' => const [Color(0xFF39205F), Color(0xFF9A75FF), Color(0xFF4A2B83), Color(0xFF21152F)],
      'ornate' => const [Color(0xFFFFF1C9), Color(0xFFD8A64E), Color(0xFFFFE6A0), Color(0xFF9B6B22)],
      _ => [theme.colorScheme.outlineVariant, theme.colorScheme.surface, theme.colorScheme.surface],
    };
    final commentColor = commentColors[1];
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .35),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 66, height: 66, padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: profileColors),
              border: Border.all(color: Colors.white.withValues(alpha: .82), width: 1.4),
              boxShadow: [
                BoxShadow(color: profileColors.last.withValues(alpha: .34), blurRadius: 18, spreadRadius: 1, offset: const Offset(0, 4)),
                BoxShadow(color: Colors.white.withValues(alpha: .34), blurRadius: 3, offset: const Offset(-1, -1)),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(shape: BoxShape.circle, color: theme.colorScheme.surface),
              child: CircleAvatar(backgroundColor: const Color(0xFF292342), child: const Icon(Icons.person_rounded, color: Colors.white)),
            ),
          ),
          const SizedBox(height: 5),
          const Text('إطار الصورة', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: commentColors),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: commentColor.withValues(alpha: .95), width: 1.8),
              boxShadow: [
                BoxShadow(color: commentColor.withValues(alpha: .30), blurRadius: 19, spreadRadius: 1, offset: const Offset(0, 5)),
                BoxShadow(color: Colors.white.withValues(alpha: .22), blurRadius: 3, offset: const Offset(-1, -1)),
                BoxShadow(color: Colors.black.withValues(alpha: .06), blurRadius: 4, offset: const Offset(0, 2)),
              ],
            ),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('عضو HALAWIN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
              SizedBox(height: 4),
              Text('هذا مثال لشكل التعليق داخل الغرفة الصوتية.', style: TextStyle(fontSize: 10, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 5),
          const Text('إطار مربع التعليق', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800)),
        ])),
      ]),
    );
  }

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
      _membershipDesignPreview(),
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
      const Divider(height: 24),
       DropdownButtonFormField<int>(
         initialValue: _wheelReferenceSpins,
         decoration: const InputDecoration(labelText: 'عدد اللفات المرجعي لحساب الظهور المتوقع'),
         items: const [
           DropdownMenuItem(value: 100, child: Text('100 لفة')),
           DropdownMenuItem(value: 1000, child: Text('1,000 لفة')),
           DropdownMenuItem(value: 10000, child: Text('10,000 لفة')),
           DropdownMenuItem(value: 100000, child: Text('100,000 لفة')),
         ],
         onChanged: _busy ? null : (value) => setState(() => _wheelReferenceSpins = value ?? 1000),
       ),
       const SizedBox(height: 8),
       Row(children: [
         const Expanded(child: Text('خانات الجوائز والاحتمالات', style: TextStyle(fontWeight: FontWeight.w900))),
         TextButton.icon(onPressed: _busy ? null : () => _editWheelSegment(), icon: const Icon(Icons.add_rounded), label: const Text('إضافة خانة')),
       ]),
       Text('مجموع الاحتمالات: ${(_wheelSegments.fold<int>(0, (sum, row) => sum + (int.tryParse((row['probabilityBps'] ?? row['probability_bps'] ?? '0').toString()) ?? 0)) / 100).toStringAsFixed(2)}%', style: const TextStyle(fontSize: 12, color: Colors.grey)),
       ..._wheelSegments.map((segment) {
         final bps = int.tryParse((segment['probabilityBps'] ?? segment['probability_bps'] ?? '0').toString()) ?? 0;
         final title = (segment['label'] ?? '').toString();
         final code = (segment['code'] ?? '').toString();
         final type = (segment['prizeType'] ?? segment['prize_type'] ?? '').toString();
         final expected = (bps / 10000 * _wheelReferenceSpins).round();
         return Card(
           margin: const EdgeInsets.only(top: 7),
           child: ListTile(
             title: Text(title.isEmpty ? code : title, style: const TextStyle(fontWeight: FontWeight.w800)),
             subtitle: Text('${(bps / 100).toStringAsFixed(2)}% • تقريباً $expected مرة من كل $_wheelReferenceSpins لفة • $type'),
             trailing: Row(mainAxisSize: MainAxisSize.min, children: [
               IconButton(onPressed: _busy ? null : () => _editWheelSegment(segment), icon: const Icon(Icons.edit_outlined)),
               IconButton(onPressed: _busy ? null : () => setState(() => _wheelSegments.removeWhere((row) => row['code']?.toString() == code)), icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent)),
             ]),
           ),
         );
       }),
       TextField(controller: _wheelVersionNotes, decoration: const InputDecoration(labelText: 'ملاحظات إصدار الاحتمالات')),
       OutlinedButton.icon(onPressed: _busy ? null : _createWheelVersion, icon: const Icon(Icons.rule_folder_outlined), label: const Text('حفظ ونشر الخانات للمستخدمين')),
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
