import 'dart:async';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/auth/supabase_auth_service.dart';
import '../../core/widgets/halawin_emblem.dart';
import 'topup_screen.dart';
import 'wheel_screen.dart';
import 'wallet_conversion_screen.dart';
import 'referrals_screen.dart';
import 'subscriptions_screen.dart';
import 'audio_hub_screen.dart';
import 'marketplace_screen.dart';
import 'activities_screen.dart';
import 'radio_playback_service.dart';

class HalawinPalette {
  static const Color plum = Color(0xFF7548E8);
  static const Color gold = Color(0xFFFFB547);
  static const Color ivory = Color(0xFFF6F5FB);
  static const Color ink = Color(0xFF211D31);
  static const Color teal = Color(0xFF21D4C2);
  static const Color midnight = Color(0xFF17152F);
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.authService,
    this.onSignOut,
  });

  final SupabaseAuthService? authService;
  final Future<void> Function()? onSignOut;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  bool _loading = true;
  String? _error;
  String _displayName = 'عضو هلا وين';
  String _phone = '';
  String _publicId = '';
  String? _membershipTitle;
  String? _membershipBadgeColor;
  String? _membershipBadgeKey;
  String _membershipProfileFrameKey = 'none';
  Timer? _notificationTimer;
  OverlayEntry? _floatingNotificationEntry;
  Timer? _floatingNotificationTimer;
  bool _checkingNotifications = false;
  int _lastNotificationId = 0;
  int _unreadNotifications = 0;
  Map<String, String> _balances = {};
  List<Map<String, dynamic>> _transactions = [];
  Map<String, dynamic> _overview = {};

  @override
  void initState() {
    super.initState();
    _loadAccount();
    WidgetsBinding.instance.addPostFrameCallback((_) => _pollNotifications(initial: true));
    _notificationTimer = Timer.periodic(const Duration(seconds: 25), (_) => _pollNotifications());
  }

  @override
  void dispose() {
    _notificationTimer?.cancel();
    _floatingNotificationTimer?.cancel();
    _floatingNotificationEntry?.remove();
    _floatingNotificationEntry = null;
    super.dispose();
  }

  Future<void> _pollNotifications({bool initial = false}) async {
    if (widget.authService == null || _checkingNotifications) return;
    _checkingNotifications = true;
    try {
      final data = await widget.authService!.getNotifications(afterId: initial ? 0 : _lastNotificationId);
      final rows = data['notifications'] is List ? (data['notifications'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
      final fresh = rows.where((row) => (int.tryParse(row['id']?.toString() ?? '') ?? 0) > _lastNotificationId).toList();
      for (final row in rows) {
        final id = int.tryParse(row['id']?.toString() ?? '') ?? 0;
        if (id > _lastNotificationId) _lastNotificationId = id;
      }
      if (!mounted) return;
      setState(() => _unreadNotifications = int.tryParse(data['unreadCount']?.toString() ?? '0') ?? 0);
      if (!initial && fresh.isNotEmpty) {
        _showFloatingNotification(fresh.last, fresh.length);
      }
    } catch (_) {
      // Notification polling must not block the rest of the app.
    } finally { _checkingNotifications = false; }
  }

  void _showFloatingNotification(Map<String, dynamic> notification, int count) {
    _floatingNotificationTimer?.cancel();
    _floatingNotificationEntry?.remove();
    final title = notification['title']?.toString().trim();
    final body = notification['body']?.toString().trim() ?? '';
    final entry = OverlayEntry(
      builder: (overlayContext) => Positioned(
        top: MediaQuery.of(overlayContext).padding.top + 8,
        left: 12,
        right: 12,
        child: Material(
          color: Colors.transparent,
          child: TweenAnimationBuilder<Offset>(
            tween: Tween(begin: const Offset(0, -1.15), end: Offset.zero),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutCubic,
            builder: (context, offset, child) => FractionalTranslation(
              translation: offset,
              child: child,
            ),
            child: GestureDetector(
              onTap: () {
                _floatingNotificationTimer?.cancel();
                _floatingNotificationEntry?.remove();
                _floatingNotificationEntry = null;
                _showNotifications();
              },
              onHorizontalDragEnd: (_) {
                _floatingNotificationTimer?.cancel();
                _floatingNotificationEntry?.remove();
                _floatingNotificationEntry = null;
              },
              child: Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xFF292347), Color(0xFF17152F), Color(0xFF211C3A)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: HalawinPalette.teal.withValues(alpha: .52), width: 1.1),
                  boxShadow: [
                    BoxShadow(color: HalawinPalette.plum.withValues(alpha: .28), blurRadius: 24, offset: const Offset(0, 9)),
                    BoxShadow(color: HalawinPalette.teal.withValues(alpha: .10), blurRadius: 16, spreadRadius: 1),
                  ],
                ),
                child: Row(children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [HalawinPalette.plum, HalawinPalette.teal]),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [BoxShadow(color: HalawinPalette.teal.withValues(alpha: .22), blurRadius: 12)],
                    ),
                    child: const Icon(Icons.notifications_active_rounded, color: Colors.white, size: 23),
                  ),
                  const SizedBox(width: 11),
                  Expanded(child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (title == null || title.isEmpty) ? 'إشعار جديد' : title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                      ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(body, maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.35)),
                      ],
                      if (count > 1) ...[
                        const SizedBox(height: 4),
                        Text('و ${count - 1} إشعارات أخرى',
                          style: const TextStyle(color: HalawinPalette.teal, fontSize: 10, fontWeight: FontWeight.w800)),
                      ],
                    ],
                  )),
                  const SizedBox(width: 7),
                  const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white54, size: 13),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
    _floatingNotificationEntry = entry;
    Overlay.of(context).insert(entry);
    _floatingNotificationTimer = Timer(const Duration(seconds: 6), () {
      entry.remove();
      if (identical(_floatingNotificationEntry, entry)) {
        _floatingNotificationEntry = null;
      }
    });
  }

  Future<void> _showNotifications() async {
    if (widget.authService == null) return;
    try {
      final data = await widget.authService!.getNotifications(afterId: 0);
      final rows = data['notifications'] is List ? (data['notifications'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList().reversed.toList() : <Map<String, dynamic>>[];
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context, isScrollControlled: true, showDragHandle: true,
        builder: (sheetContext) => SafeArea(child: SizedBox(
          height: MediaQuery.of(sheetContext).size.height * .68,
          child: Column(children: [
            const Padding(padding: EdgeInsets.all(14), child: Text('الإشعارات', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
            Expanded(child: rows.isEmpty ? const Center(child: Text('لا توجد إشعارات حالياً.')) : ListView.separated(
              itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, index) {
                final row = rows[index];
                final id = int.tryParse(row['id']?.toString() ?? '') ?? 0;
                final read = row['read_at'] != null;
                return ListTile(
                  leading: CircleAvatar(backgroundColor: read ? Colors.grey.withValues(alpha: .12) : HalawinPalette.teal.withValues(alpha: .16), child: Icon(read ? Icons.notifications_none_rounded : Icons.notifications_active_rounded, color: read ? Colors.grey : HalawinPalette.plum)),
                  title: Text(row['title']?.toString() ?? 'إشعار', style: TextStyle(fontWeight: read ? FontWeight.w500 : FontWeight.w900)),
                  subtitle: Text(row['body']?.toString() ?? ''),
                  onTap: read || id <= 0 ? null : () async { await widget.authService!.markNotificationRead(id); if (sheetContext.mounted) Navigator.pop(sheetContext); await _pollNotifications(initial: true); },
                );
              },
            )),
          ]),
        )),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تحميل الإشعارات.')));
    }
  }

  Future<void> _loadAccount() async {
    if (widget.authService == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.authService!.getCurrentUser(),
        widget.authService!.getEconomyBalances(),
        widget.authService!.getEconomyTransactions(),
        widget.authService!.getPublicOverview(),
      ]);
      final userData = results[0] as Map<String, dynamic>;
      final economyData = results[1] as Map<String, dynamic>;
      final history = results[2] as List<Map<String, dynamic>>;
      final overview = results[3] as Map<String, dynamic>;
      if (overview['radioEnabled'] == false) {
        await RadioPlaybackService.instance.stop();
      }
      final user = userData['user'];
      final rows = economyData['balances'];
      final balances = <String, String>{};
      if (rows is List) {
        for (final row in rows.whereType<Map>()) {
          final code = row['unit_code']?.toString();
          if (code != null) balances[code] = row['balance']?.toString() ?? '0';
        }
      }
      if (!mounted) return;
      setState(() {
        _displayName = user is Map
            ? (user['display_name'] ?? 'عضو هلا وين').toString()
            : 'عضو هلا وين';
        _phone = user is Map ? (user['phone_e164'] ?? '').toString() : '';
        _publicId = user is Map ? (user['public_id'] ?? '').toString() : '';
        _membershipTitle = user is Map && user['membership_title'] != null ? user['membership_title'].toString() : null;
        _membershipBadgeColor = user is Map && user['membership_badge_color'] != null ? user['membership_badge_color'].toString() : null;
        _membershipBadgeKey = user is Map && user['membership_badge_key'] != null ? user['membership_badge_key'].toString() : null;
        _membershipProfileFrameKey = user is Map ? (user['membership_profile_frame_key']?.toString() ?? 'none') : 'none';
        _balances = balances;
        _transactions = history;
        _overview = overview;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر تحميل بيانات الحساب الآن. اسحب للأسفل لإعادة المحاولة.';
      });
    }
  }

  String _balance(String code) => _balances[code] ?? '0';

  Future<void> _editDisplayName() async {
    if (widget.authService == null) return;
    final controller = TextEditingController(text: _displayName);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تعديل الاسم الظاهر'),
        content: TextField(controller: controller, autofocus: true, maxLength: 40,
          decoration: const InputDecoration(labelText: 'الاسم الظاهر')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('حفظ')),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().length < 2 || value.trim().length > 40) return;
    try {
      await widget.authService!.updateMyProfile(displayName: value);
      await _loadAccount();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تحديث الاسم الظاهر.')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تعذر تحديث الاسم. حاول مجدداً.')));
    }
  }

  Future<void> _openWheel() async {
    if (widget.authService == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WheelScreen(
        authService: widget.authService!,
        onBalancesChanged: _loadAccount,
      ),
    ));
  }

  Future<void> _openTopup() async {
    if (widget.authService == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TopupScreen(
        authService: widget.authService!,
        onCompleted: _loadAccount,
      ),
    ));
  }

  Future<void> _openWalletConversion() async {
    if (widget.authService == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => WalletConversionScreen(
        authService: widget.authService!,
        walletBalance: _balance('WALLET'),
        onCompleted: _loadAccount,
      ),
    ));
  }

  Future<void> _openReferrals() async {
    if (widget.authService == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReferralsScreen(authService: widget.authService!),
    ));
  }

  Future<void> _openSubscriptions() async {
    if (widget.authService == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SubscriptionsScreen(
        authService: widget.authService!,
        onBalancesChanged: _loadAccount,
      ),
    ));
  }

  Future<void> _openAudioHub() async {
    if (widget.authService == null) return;
    if (_overview['radioEnabled'] == false) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('الراديو متوقف حالياً من الإدارة.')));
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AudioHubScreen(auth: widget.authService!),
    ));
  }

  Future<void> _openMarketplace() async {
    if (widget.authService == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MarketplaceScreen(auth: widget.authService!, onBalancesChanged: _loadAccount),
    ));
  }

  Future<void> _openActivities() async {
    if (widget.authService == null) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ActivitiesScreen(auth: widget.authService!, onBalancesChanged: _loadAccount),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _homePage(),
      _discoverPage(),
      _rewardsPage(),
      _accountPage(),
    ];
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        elevation: 0,
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          const HalawinEmblem(size: 30),
          const SizedBox(width: 9),
          Text('HALAWIN', style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.4,
          )),
        ]),
        actions: [
          IconButton(
            tooltip: 'تحديث البيانات',
            onPressed: _loading ? null : _loadAccount,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'الإشعارات',
            onPressed: _showNotifications,
            icon: Badge(
              isLabelVisible: _unreadNotifications > 0,
              label: Text(_unreadNotifications > 99 ? '99+' : '$_unreadNotifications'),
              child: const Icon(Icons.notifications_none_rounded),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Stack(
        children: [
          Positioned(
            top: -90, right: -85,
            child: _ambientOrb(230, HalawinPalette.plum.withValues(alpha: .075)),
          ),
          Positioned(
            bottom: 80, left: -100,
            child: _ambientOrb(220, HalawinPalette.teal.withValues(alpha: .075)),
          ),
          RefreshIndicator(
            color: HalawinPalette.teal,
            onRefresh: _loadAccount,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: pages[_selectedIndex],
            ),
          ),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _radioMiniControl(),
          NavigationBar(
        backgroundColor: Theme.of(context).colorScheme.surface,
        indicatorColor: HalawinPalette.teal.withValues(alpha: .18),
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) => setState(() => _selectedIndex = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: 'الرئيسية'),
          NavigationDestination(icon: Icon(Icons.explore_rounded), label: 'اكتشف'),
          NavigationDestination(icon: Icon(Icons.card_giftcard_rounded), label: 'المكافآت'),
          NavigationDestination(icon: Icon(Icons.person_outline_rounded), label: 'حسابي'),
        ],
          ),
        ],
      ),
    );
  }

  Widget _radioMiniControl() {
    if (_overview['radioEnabled'] == false) return const SizedBox.shrink();
    final radio = RadioPlaybackService.instance;
    return ValueListenableBuilder<bool>(
      valueListenable: radio.isPlaying,
      builder: (context, playing, child) {
        return Container(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 5),
          padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 8, 6),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: HalawinPalette.teal.withValues(alpha: .35)),
            boxShadow: [BoxShadow(color: HalawinPalette.plum.withValues(alpha: .07), blurRadius: 12, offset: const Offset(0, 3))],
          ),
          child: Row(children: [
            const Icon(Icons.radio_rounded, color: HalawinPalette.teal, size: 22),
            const SizedBox(width: 9),
            Expanded(child: InkWell(
              onTap: _openAudioHub,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(radio.activeTitle ?? 'إذاعة هلا وين', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                Text(radio.activeTitle == null ? 'اختر قناة وابدأ الاستماع' : (playing ? 'تعمل الآن • تستمر أثناء التنقل' : 'متوقفة مؤقتاً'),
                  style: TextStyle(fontSize: 10, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ]),
            )),
            IconButton(
              tooltip: playing ? 'إيقاف مؤقت' : 'تشغيل',
              onPressed: radio.activeUrl == null ? _openAudioHub : radio.toggle,
              icon: Icon(playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, color: HalawinPalette.plum, size: 28),
            ),
            IconButton(tooltip: 'اختيار محطة', onPressed: _openAudioHub, icon: const Icon(Icons.tune_rounded, size: 20)),
          ]),
        );
      },
    );
  }

  Widget _homePage() => ListView(
        key: const ValueKey('home'),
        padding: const EdgeInsets.all(18),
        children: [
          _heroCard(),
          const SizedBox(height: 16),
          if (_error != null) _errorCard(),
          _sectionTitle('أرصدتك في هلا وين', 'رصيد المحفظة لا يُسحب ويُحوّل إلى توكنز فقط'),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _balanceCard('رصيد المحفظة (ل.س)', _balance('WALLET'), Icons.account_balance_wallet_rounded)),
            const SizedBox(width: 10),
            Expanded(child: _balanceCard('النقاط', _balance('POINTS'), Icons.stars_rounded)),
            const SizedBox(width: 10),
            Expanded(child: _balanceCard('التوكنز', _balance('TOKENS'), Icons.token_rounded)),
          ]),
          const SizedBox(height: 22),
          _sectionTitle('اكتشف هلا وين', 'الترفيه والتواصل والجوائز'),
          const SizedBox(height: 10),
          _featureGrid(),
          const SizedBox(height: 18),
          _statusTile(
            Icons.graphic_eq_rounded,
            (_overview['room'] is Map ? (_overview['room'] as Map)['title'] : null)?.toString() ?? 'الغرفة المباشرة',
            (_overview['room'] is Map ? (_overview['room'] as Map)['description'] : null)?.toString() ?? 'الغرفة الرسمية مغلقة حالياً',
            (_overview['room'] is Map ? (_overview['room'] as Map)['status'] : null)?.toString() ?? 'غير متاحة',
          ),
          const SizedBox(height: 10),
          _statusTile(
            Icons.radio_rounded,
            'إذاعة هلا وين',
            'القنوات المتاحة: ${(_overview['radio'] is List ? (_overview['radio'] as List).length : 0)}',
            (_overview['radio'] is List && (_overview['radio'] as List).isNotEmpty) ? 'متاحة' : 'غير مفعّلة',
          ),
          const SizedBox(height: 20),
        ],
      );

  Widget _discoverPage() => ListView(
        key: const ValueKey('discover'),
        padding: const EdgeInsets.all(18),
        children: [
          _sectionTitle('اكتشف', 'مساحات هلا وين'),
          const SizedBox(height: 14),
          _featureActionCard(Icons.emoji_events_rounded, 'المسابقات', 'شارك في المسابقات والاختبارات واختبر معلوماتك واحصل على نقاط المكافآت.', 'استعرض الأنشطة', _openActivities),
          _featureActionCard(Icons.casino_rounded, 'عجلة الجوائز', 'احتمالات معلنة وجوائز متعددة مع نتيجة يحددها الخادم.', 'افتح العجلة', _openWheel),
          _featureActionCard(Icons.workspace_premium_rounded, 'اشتراكات HALAWIN', 'باقات ومزايا إضافية تُشترى بالتوكنز الداخلية.', 'استعرض الباقات', _openSubscriptions),
          _featureActionCard(Icons.storefront_rounded, 'متجر HALAWIN', 'منتجات وجوائز تُطلب بالتوكنز وتُجهّز بعد مراجعة الإدارة.', 'تصفح المنتجات', _openMarketplace),
          _featureActionCard(Icons.radio_rounded, 'الراديو', 'استمع إلى القنوات والبرامج الصوتية المنشورة.', 'فتح الراديو', _openAudioHub),
          _featureActionCard(Icons.graphic_eq_rounded, 'الغرفة المباشرة', 'استمع إلى بث الغرفة الرسمية عند بدء البث.', 'فتح الغرفة', _openAudioHub),
          _featureActionCard(Icons.task_alt_rounded, 'المهام والمكافآت', 'تابع تقدمك واستلم النقاط عند استيفاء شروط المهام.', 'افتح المهام', _openActivities),
        ],
      );

  Widget _rewardsPage() => ListView(
        key: const ValueKey('rewards'),
        padding: const EdgeInsets.all(18),
        children: [
          _sectionTitle('المكافآت والمحفظة', 'رصيد محفظة غير قابل للسحب وسجل الحركات'),
          const SizedBox(height: 12),
          _balanceCard('نقاط المكافآت', _balance('POINTS'), Icons.stars_rounded, wide: true),
          const SizedBox(height: 10),
          _balanceCard('توكنز المنصة', _balance('TOKENS'), Icons.token_rounded, wide: true),
          const SizedBox(height: 10),
          _balanceCard('رصيد المحفظة (ل.س)', _balance('WALLET'), Icons.account_balance_wallet_rounded, wide: true),
          const SizedBox(height: 12),
          SizedBox(width:double.infinity,child:OutlinedButton.icon(
            onPressed:_openWalletConversion,
            icon:const Icon(Icons.currency_exchange_rounded),
            label:const Text('تحويل رصيد المحفظة إلى توكنز'),
            style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:13)),
          )),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _openTopup,
              icon: const Icon(Icons.add_card_rounded),
              label: const Text('شحن التوكنز عبر شام كاش'),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
            ),
          ),
          const SizedBox(height: 22),
          _sectionTitle('آخر الحركات', 'أحدث 20 حركة مسجلة'),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
          else if (_transactions.isEmpty)
            _emptyCard('لا توجد حركات مسجلة حتى الآن.')
          else
            ..._transactions.map(_transactionTile),
          const SizedBox(height: 20),
          Text(
            'لا يوجد سحب نقدي. شحن التوكنز يتم عبر شام كاش بعد مراجعة المدير واعتماد الطلب.',
            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5, fontSize: 12),
          ),
        ],
      );

  Widget _accountPage() => ListView(
        key: const ValueKey('account'),
        padding: const EdgeInsets.all(18),
        children: [
          _sectionTitle('حسابي', 'إعدادات الحساب والجلسة'),
          const SizedBox(height: 14),
          Card(
            color: Theme.of(context).colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                Container(
                  width: 62, height: 62, padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: _membershipProfileFrameKey == 'none' ? null : LinearGradient(colors: switch (_membershipProfileFrameKey) {
                      'royal' => const [Color(0xFFFFD978), Color(0xFF9B6B22), Color(0xFFFFE7A8)],
                      'aurora' => const [Color(0xFF21D4C2), Color(0xFF7548E8), Color(0xFFB7A1FF)],
                      'gold' => const [Color(0xFFFFE6A0), Color(0xFFB57A20), Color(0xFFFFD36B)],
                      _ => const [Color(0xFFC9A7FF), Color(0xFF7548E8), Color(0xFF4A2B9A)],
                    }),
                    border: _membershipProfileFrameKey == 'none' ? Border.all(color: Theme.of(context).colorScheme.outlineVariant) : null,
                    boxShadow: _membershipProfileFrameKey == 'none' ? null : [BoxShadow(color: HalawinPalette.plum.withValues(alpha: .22), blurRadius: 13, spreadRadius: 1)],
                  ),
                  child: const CircleAvatar(
                    backgroundColor: HalawinPalette.plum,
                    child: Icon(Icons.person_rounded, color: Colors.white, size: 30),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(_displayName, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                    if (_membershipTitle != null) ...[
                      const SizedBox(width: 6),
                      Icon(switch (_membershipBadgeKey) {
                        'pro' => Icons.verified_rounded,
                        'plus' => Icons.workspace_premium_rounded,
                        'vip' => Icons.stars_rounded,
                        'royal' => Icons.diamond_rounded,
                        _ => Icons.workspace_premium_rounded,
                      }, size: 18,
                        color: Color(int.tryParse((_membershipBadgeColor ?? '#FFB547').replaceFirst('#','FF'), radix: 16) ?? 0xFFFFB547)),
                    ],
                    IconButton(onPressed: _editDisplayName, tooltip: 'تعديل الاسم', icon: const Icon(Icons.edit_rounded, size: 17)),
                  ]),
                  if (_membershipTitle != null)
                    Text(_membershipTitle!, style: const TextStyle(color: HalawinPalette.gold, fontSize: 11, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text('معرّفك: ${_publicId.isEmpty ? '—' : _publicId}', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 11)),
                  Text('الهاتف: $_phone', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12)),
                ])),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          _settingsTile(Icons.verified_user_outlined, 'أمان الحساب', 'تسجيل الدخول برقم الهاتف وكلمة المرور'),
          Card(child:ListTile(
            leading:const Icon(Icons.group_add_rounded,color:HalawinPalette.plum),
            title:const Text('دعوة الأصدقاء'),
            subtitle:const Text('شارك رمزك وتابع الإحالات والمكافآت'),
            trailing:const Icon(Icons.chevron_left_rounded),
            onTap:_openReferrals,
          )),
          _settingsTile(Icons.language_rounded, 'اللغة', 'العربية'),
          _settingsTile(Icons.info_outline_rounded, 'عن HALAWIN', 'PLAY • CONNECT • WIN'),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: widget.onSignOut,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('تسجيل الخروج'),
            style: OutlinedButton.styleFrom(
              foregroundColor: HalawinPalette.plum,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
          const SizedBox(height: 20),
        ],
      );

  Widget _heroCard() => Container(
        padding: const EdgeInsets.all(23),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF8259F1), HalawinPalette.plum, Color(0xFF211B48)],
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
          ),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: HalawinPalette.teal.withValues(alpha: .42), width: 1.1),
          boxShadow: [
            BoxShadow(color: HalawinPalette.plum.withValues(alpha: .28), blurRadius: 25, offset: const Offset(0, 12)),
            BoxShadow(color: HalawinPalette.teal.withValues(alpha: .09), blurRadius: 18, offset: const Offset(-5, -4)),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              top: -42, left: -35,
              child: _ambientOrb(125, HalawinPalette.teal.withValues(alpha: .20)),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 7, height: 7,
                  decoration: const BoxDecoration(color: HalawinPalette.teal, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                const Text('PLAY • CONNECT • WIN', textDirection: TextDirection.ltr,
                    style: TextStyle(color: HalawinPalette.gold, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
              ]),
              const SizedBox(height: 14),
              Text('أهلاً $_displayName', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              const Text('عالمك للترفيه والتواصل والجوائز.', style: TextStyle(color: Color(0xD1FFFFFF), height: 1.6)),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .11),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: HalawinPalette.teal.withValues(alpha: .38)),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .12), blurRadius: 12, offset: const Offset(0, 5))],
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.stars_rounded, color: HalawinPalette.gold, size: 20),
                  const SizedBox(width: 8),
                  Text('نقاطك: ${_balance('POINTS')}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                ]),
              ),
            ]),
          ],
        ),
      );

  Widget _ambientOrb(double size, Color color) => Container(
        width: size, height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle, color: color,
          boxShadow: [BoxShadow(color: color, blurRadius: 48, spreadRadius: 12)],
        ),
      );

  Widget _sectionTitle(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.onSurface)),
          const SizedBox(height: 3),
          Text(subtitle, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      );

  Widget _balanceCard(String title, String amount, IconData icon, {bool wide = false}) => Card(
        color: Theme.of(context).colorScheme.surface,
        child: Padding(
          padding: EdgeInsets.all(wide ? 16 : 12),
          child: Row(
            children: [
              Icon(icon, color: HalawinPalette.teal, size: wide ? 25 : 21),
              SizedBox(width: wide ? 12 : 7),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: wide ? 14 : 11, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 4),
                Text(_loading ? '…' : amount, style: TextStyle(fontWeight: FontWeight.w900, fontSize: wide ? 20 : 16, color: HalawinPalette.plum)),
              ])),
            ],
          ),
        ),
      );

  Widget _featureGrid() {
    const features = [
      (Icons.emoji_events_rounded, 'تحديات المسابقات'),
      (Icons.quiz_rounded, 'الاختبارات'),
      (Icons.casino_rounded, 'عجلة الجوائز'),
      (Icons.radio_rounded, 'الراديو'),
      (Icons.graphic_eq_rounded, 'الغرفة المباشرة'),
      (Icons.task_alt_rounded, 'المهام'),
      (Icons.card_giftcard_rounded, 'الهدايا'),
      (Icons.storefront_rounded, 'المتجر'),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.8,
      children: features.map((item) => Card(
        color: Theme.of(context).colorScheme.surface,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: item.$2 == 'الراديو' || item.$2 == 'الغرفة المباشرة' ? _openAudioHub : item.$2 == 'المتجر' ? _openMarketplace : item.$2 == 'المسابقات' || item.$2 == 'الاختبارات' || item.$2 == 'المهام' ? _openActivities : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Icon(item.$1, color: HalawinPalette.teal, size: 26),
              const SizedBox(width: 9),
              Expanded(child: Text(item.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
            ]),
          ),
        ),
      )).toList(),
    );
  }

  Widget _featureActionCard(IconData icon, String title, String description, String action, VoidCallback onTap) => Card(
        color: Theme.of(context).colorScheme.surface,
        margin: const EdgeInsets.only(bottom: 11),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            leading: CircleAvatar(
              backgroundColor: HalawinPalette.plum.withValues(alpha: .1),
              child: Icon(icon, color: HalawinPalette.plum),
            ),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Padding(padding: const EdgeInsets.only(top: 5), child: Text(description)),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
          ),
        ),
      );

  Widget _statusTile(IconData icon, String title, String subtitle, String status) => Card(
        color: Theme.of(context).colorScheme.surface,
        child: ListTile(
          leading: Icon(icon, color: HalawinPalette.teal, size: 28),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Text(subtitle),
          trailing: Text(status, style: const TextStyle(color: HalawinPalette.plum, fontSize: 11, fontWeight: FontWeight.bold)),
        ),
      );

  Widget _largeFeature(IconData icon, String title, String description, String status) => Card(
        color: Theme.of(context).colorScheme.surface,
        margin: const EdgeInsets.only(bottom: 11),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          leading: CircleAvatar(backgroundColor: HalawinPalette.plum.withOpacity(.1),
              child: Icon(icon, color: HalawinPalette.plum)),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: Padding(padding: const EdgeInsets.only(top: 5), child: Text(description)),
          trailing: Text(status, style: const TextStyle(fontSize: 10, color: HalawinPalette.plum)),
        ),
      );

  Widget _transactionTile(Map<String, dynamic> row) {
    final side = row['side']?.toString() ?? '';
    final amount = row['amount']?.toString() ?? '0';
    final unit = row['unit_code']?.toString() ?? '';
    final incoming = side == 'credit';
    return Card(
      color: Theme.of(context).colorScheme.surface,
      child: ListTile(
        leading: Icon(incoming ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: incoming ? Colors.green : Colors.deepOrange),
        title: Text('${incoming ? '+' : '-'}$amount $unit',
            style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text(row['source_type']?.toString() ?? 'حركة داخلية'),
      ),
    );
  }

  Widget _settingsTile(IconData icon, String title, String subtitle) => Card(
        color: Theme.of(context).colorScheme.surface,
        child: ListTile(
          leading: Icon(icon, color: HalawinPalette.teal),
          title: Text(title),
          subtitle: Text(subtitle),
        ),
      );

  Widget _emptyCard(String message) => Card(
        color: Theme.of(context).colorScheme.surface,
        child: Padding(padding: const EdgeInsets.all(18), child: Text(message, textAlign: TextAlign.center)),
      );

  Widget _errorCard() => Card(
        color: Theme.of(context).colorScheme.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ),
      );
}
