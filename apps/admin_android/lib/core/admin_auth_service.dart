import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminAuthService {
  static const authBaseUrl = 'https://etiyqwwqyvhchyvdneme.supabase.co/auth/v1';
  static const apiBaseUrl = 'https://etiyqwwqyvhchyvdneme.supabase.co/functions/v1/halawin-api';
  static const _publishableKey = 'sb_publishable_bJHGwexwO6EQzPHy8iEZLg_LN1VA0gd';
  static const _jwtKey = 'halawin_admin_jwt';
  static const _refreshKey = 'halawin_admin_refresh_token';
  static const _storage = FlutterSecureStorage();
  final SupabaseClient _realtime = SupabaseClient('https://etiyqwwqyvhchyvdneme.supabase.co', _publishableKey);
  RealtimeChannel? _liveRoomCommentsChannel;

  final Dio _auth = Dio(BaseOptions(
    baseUrl: '$authBaseUrl/',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
    headers: {
      'Content-Type': 'application/json',
      'apikey': _publishableKey,
    },
  ))..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    options.path = options.path.replaceFirst(RegExp(r'^/+'), '');
    handler.next(options);
  }));
  final Dio _api = Dio(BaseOptions(
    baseUrl: '$apiBaseUrl/',
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 25),
    headers: {'Content-Type': 'application/json'},
  ))..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
    options.path = options.path.replaceFirst(RegExp(r'^/+'), '');
    handler.next(options);
  }));

  String? _jwt;
  String? _refreshToken;

  Future<void> initialize() async {
    _jwt ??= await _storage.read(key: _jwtKey);
    _refreshToken ??= await _storage.read(key: _refreshKey);
  }

  Future<void> _saveSession(dynamic data) async {
    if (data is! Map || data['access_token'] is! String || data['refresh_token'] is! String) {
      throw Exception('لم يستلم التطبيق جلسة Supabase صالحة.');
    }
    _jwt = data['access_token'] as String;
    _refreshToken = data['refresh_token'] as String;
    await _storage.write(key: _jwtKey, value: _jwt);
    await _storage.write(key: _refreshKey, value: _refreshToken);
  }

  Future<void> _refreshSession() async {
    await initialize();
    if (_refreshToken == null || _refreshToken!.isEmpty) {
      throw Exception('انتهت جلسة الإدارة. سجّل الدخول مجدداً.');
    }
    final response = await _auth.post(
      '/token',
      queryParameters: {'grant_type': 'refresh_token'},
      data: {'refresh_token': _refreshToken},
      options: Options(validateStatus: (status) => status != null && status < 500),
    );
    if (response.statusCode == null || response.statusCode! >= 400) {
      await signOut();
      throw Exception('انتهت جلسة الإدارة. سجّل الدخول مجدداً.');
    }
    await _saveSession(response.data);
  }

  Future<void> signIn({required String email, required String password}) async {
    await initialize();
    final response = await _auth.post(
      '/token',
      queryParameters: {'grant_type': 'password'},
      data: {'email': email.trim(), 'password': password},
      options: Options(validateStatus: (status) => status != null && status < 500),
    );
    if (response.statusCode == null || response.statusCode! >= 400) {
      final data = response.data;
      final message = data is Map ? (data['msg'] ?? data['message'] ?? data['error_description'] ?? data['error']) : null;
      throw Exception(message?.toString() ?? 'تعذر تسجيل الدخول. تحقق من البريد وكلمة المرور.');
    }
    await _saveSession(response.data);

    final bootstrap = await _api.post(
      '/api/v1/admin/bootstrap/claim-first-owner',
      options: Options(
        headers: {'Authorization': 'Bearer $_jwt'},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if (bootstrap.statusCode == 403) {
      final code = bootstrap.data is Map ? bootstrap.data['error']?.toString() : null;
      if (code == 'owner_identity_not_verified') {
        throw Exception('يجب تأكيد البريد الإلكتروني قبل تفعيل صلاحية المالك.');
      }
      throw Exception('هذا الحساب لا يملك صلاحية الإدارة: ${code ?? 'forbidden'}');
    }
    if (bootstrap.statusCode == 409) {
      final code = bootstrap.data is Map ? bootstrap.data['error']?.toString() : null;
      if (code != 'first_owner_already_claimed') {
        throw Exception('تعذر تفعيل المالك: ${code ?? 'conflict'}');
      }
    } else if (bootstrap.statusCode == null || bootstrap.statusCode! >= 400) {
      throw Exception('تعذر تفعيل المالك عبر Supabase (HTTP ${bootstrap.statusCode ?? 'بدون استجابة'}).');
    }
    await verifyAdmin();
  }

  Future<void> signUpOwner({required String email, required String password}) async {
    await initialize();
    if (email.trim().toLowerCase() != 'mhamadkors2@gmail.com') {
      throw Exception('إنشاء حساب المالك الأول متاح للبريد المعتمد فقط.');
    }
    if (password.length < 10) {
      throw Exception('استخدم كلمة مرور لا تقل عن 10 أحرف.');
    }
    final response = await _auth.post(
      '/signup',
      data: {'email': email.trim(), 'password': password, 'data': {'name': 'HALAWIN Owner'}},
      options: Options(validateStatus: (status) => status != null && status < 500),
    );
    if (response.statusCode == null || response.statusCode! >= 400) {
      final data = response.data;
      final message = data is Map ? (data['msg'] ?? data['message'] ?? data['error_description'] ?? data['error']) : null;
      throw Exception(message?.toString() ?? 'تعذر إنشاء حساب المالك.');
    }
  }

  Options get _authOptions => Options(
    headers: _jwt == null ? const {} : {'Authorization': 'Bearer $_jwt'},
  );

  Future<Map<String, dynamic>> verifyAdmin() async {
    await _refreshSession();
    final response = await _api.get('/api/v1/admin/me', options: _authOptions);
    final data = Map<String, dynamic>.from(response.data as Map);
    return data;
  }

  Future<List<Map<String, dynamic>>> getTopups() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/topups', options: _authOptions);
    final rows = (response.data as Map)['orders'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> reviewTopup({required String orderId, required String decision}) async {
    await initialize();
    await _api.post('/api/v1/admin/topups/$orderId/review',
      data: {
        'decision': decision,
        'note': decision == 'approve' ? 'تم التحقق من التحويل يدوياً.' : 'لم يتم تأكيد وصول التحويل.',
      },
      options: _authOptions,
    );
  }

  Future<Map<String, dynamic>> getDashboard() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/dashboard', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getAdminNotifications() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/notifications', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> sendNotification({
    required String title,
    required String body,
    required String audience,
    String? publicId,
  }) async {
    await initialize();
    final response = await _api.post('/api/v1/admin/notifications', data: {
      'title': title,
      'body': body,
      'audience': audience,
      'notificationType': 'announcement',
      if (publicId != null && publicId.trim().isNotEmpty) 'publicId': publicId.trim(),
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> subscribeLiveRoomComments({
    required void Function(Map<String, dynamic>) onComment,
    required void Function(String userId, bool banned) onBan,
    void Function(Map<String, dynamic>)? onGift,
    void Function(Map<String, dynamic>)? onReaction,
  }) async {
    await unsubscribeLiveRoomComments();
    final channel = _realtime.channel(
      'halawin:live:main',
      opts: const RealtimeChannelConfig(private: true),
    );
    channel.onBroadcast(event: 'comment', callback: (payload) {
      final raw = payload['payload'];
      if (raw is Map) onComment(Map<String, dynamic>.from(raw));
    });
    channel.onBroadcast(event: 'gift', callback: (payload) {
      final raw = payload['payload'];
      if (raw is Map) onGift?.call(Map<String, dynamic>.from(raw));
    });
    channel.onBroadcast(event: 'reaction', callback: (payload) {
      final raw = payload['payload'];
      if (raw is Map) onReaction?.call(Map<String, dynamic>.from(raw));
    });
    channel.onBroadcast(event: 'comment_ban', callback: (payload) {
      final raw = payload['payload'];
      if (raw is Map) {
        final userId = raw['user_id']?.toString() ?? '';
        if (userId.isNotEmpty) onBan(userId, raw['banned'] == true);
      }
    });
    _liveRoomCommentsChannel = channel;
    channel.subscribe();
  }

  Future<void> unsubscribeLiveRoomComments() async {
    final channel = _liveRoomCommentsChannel;
    _liveRoomCommentsChannel = null;
    if (channel != null) {
      await _realtime.removeChannel(channel);
    }
  }

  Future<List<Map<String, dynamic>>> getLiveRoomBans() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/live-room/bans', options: _authOptions);
    final rows = (response.data as Map)['bans'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> banLiveRoomUser({required String userId, required String reason}) async {
    await initialize();
    await _api.post('/api/v1/admin/live-room/users/$userId/ban',
      data: {'reason': reason}, options: _authOptions);
  }

  Future<void> unbanLiveRoomUser({required String userId}) async {
    await initialize();
    await _api.post('/api/v1/admin/live-room/users/$userId/unban', options: _authOptions);
  }

  Future<Map<String, dynamic>> getLiveRoom() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/live-room', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getLiveRoomAudioIceServers() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/live-room/audio/ice-servers', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> publishLiveRoomAudio({required String sdp, required String mid}) async {
    await initialize();
    final response = await _api.post('/api/v1/admin/live-room/audio/publish', data: {
      'sessionDescription': {'type': 'offer', 'sdp': sdp},
      'mid': mid,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> stopLiveRoomAudio() async {
    await initialize();
    await _api.post('/api/v1/admin/live-room/audio/stop', options: _authOptions);
  }

  Future<Map<String, dynamic>> getLiveRoomActivity({String? after}) async {
    await initialize();
    final response = await _api.get('/api/v1/admin/live-room/activity', queryParameters: {
      if (after != null && after.isNotEmpty) 'after': after,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> moderateLiveRoomComment({required int commentId, required String status}) async {
    await initialize();
    await _api.post('/api/v1/admin/live-room/comments/$commentId/moderate',
      data: {'status': status}, options: _authOptions);
  }

  Future<Map<String, dynamic>> getLiveRoomSignals({int? afterId}) async {
    await initialize();
    final response = await _api.get('/api/v1/admin/live-room/signals', queryParameters: {
      if (afterId != null) 'afterId': afterId,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> sendLiveRoomSignal({required String eventType, String? targetId, Map<String, dynamic> payload = const {}}) async {
    await initialize();
    await _api.post('/api/v1/admin/live-room/signals', data: {
      'eventType': eventType,
      'targetId': targetId,
      'payload': payload,
    }, options: _authOptions);
  }

  Future<Map<String, dynamic>> saveLiveRoom({
    required String title,
    required String description,
    required String status,
    required bool adminOnlyPublish,
    required bool allowComments,
    required bool allowReactions,
    required bool allowGifts,
    required String streamUrl,
    bool questionEnabled = false,
    String questionText = '',
  }) async {
    await initialize();
    final response = await _api.put('/api/v1/admin/live-room', data: {
      'title': title,
      'description': description,
      'status': status,
      'adminOnlyPublish': adminOnlyPublish,
      'allowComments': allowComments,
      'allowReactions': allowReactions,
      'allowGifts': allowGifts,
      'streamUrl': streamUrl.trim().isEmpty ? null : streamUrl.trim(),
      'questionEnabled': questionEnabled,
      'questionText': questionText,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<bool> getRadioEnabled() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/radio/settings', options: _authOptions);
    return (response.data as Map)['enabled'] != false;
  }

  Future<void> setRadioEnabled(bool enabled) async {
    await initialize();
    await _api.put('/api/v1/admin/radio/settings', data: {'enabled': enabled}, options: _authOptions);
  }

  Future<List<Map<String, dynamic>>> getRadioChannels() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/radio/channels', options: _authOptions);
    final rows = (response.data as Map)['channels'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> saveRadioChannel({
    String? id,
    required String code,
    required String title,
    required String description,
    required String streamUrl,
    required bool isActive,
    required int sortOrder,
  }) async {
    await initialize();
    final data = {
      'code': code,
      'title': title,
      'description': description,
      'streamUrl': streamUrl.trim().isEmpty ? null : streamUrl.trim(),
      'isActive': isActive,
      'sortOrder': sortOrder,
    };
    try {
      if (id == null) {
        await _api.post('/api/v1/admin/radio/channels', data: data, options: _authOptions);
      } else {
        await _api.put('/api/v1/admin/radio/channels/$id', data: data, options: _authOptions);
      }
    } on DioException catch (error) {
      final response = error.response?.data;
      final code = response is Map ? response['error']?.toString() : null;
      final message = switch (code) {
        'validation_error' => 'بيانات القناة غير مطابقة للشروط. تحقق من رمز القناة ورابط البث.',
        'active_channel_requires_stream_url' => 'لا يمكن تفعيل قناة جديدة دون رابط بث HTTPS.',
        'active_channel_requires_stream_or_active_track' => 'لتفعيل القناة أضف رابط بث HTTPS أو مقطعاً صوتياً فعالاً إلى قائمة التشغيل.',
        'radio_channel_code_exists' => 'رمز القناة مستخدم مسبقاً. اختر رمزاً آخر.',
        'radio_channel_not_found' => 'القناة المطلوب تعديلها غير موجودة.',
        'forbidden' => 'ليس لديك صلاحية إدارة القنوات الإذاعية.',
        'unauthorized' => 'انتهت جلسة الإدارة. سجّل الدخول مجدداً.',
        _ => null,
      };
      throw Exception(message ?? 'تعذر حفظ القناة (HTTP ${error.response?.statusCode ?? 'غير معروف'}). راجع بيانات القناة وحاول مجدداً.');
    }
  }

  Future<List<Map<String, dynamic>>> getRadioTracks({String? channelId}) async {
    await initialize();
    final response = await _api.get('/api/v1/admin/radio/tracks',
      queryParameters: {if (channelId != null) 'channelId': channelId}, options: _authOptions);
    final rows = (response.data as Map)['tracks'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> uploadRadioTrack({
    required String channelId,
    required String title,
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required int sortOrder,
  }) async {
    await initialize();
    if (_jwt == null || _jwt!.isEmpty) throw Exception('جلسة الإدارة غير متاحة.');
    if (bytes.isEmpty || bytes.lengthInBytes > 52428800) throw Exception('حجم الملف يجب ألا يتجاوز 50 ميغابايت.');
    final safeName = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final objectKey = '$channelId/${DateTime.now().millisecondsSinceEpoch}_$safeName';
    final storage = Dio(BaseOptions(
      baseUrl: 'https://etiyqwwqyvhchyvdneme.supabase.co/storage/v1/',
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ));
    await storage.post('object/radio-audio/$objectKey', data: bytes,
      options: Options(headers: {
        'apikey': _publishableKey,
        'Authorization': 'Bearer $_jwt',
        'Content-Type': mimeType,
        'x-upsert': 'false',
      }));
    final response = await _api.post('/api/v1/admin/radio/tracks', data: {
      'channelId': channelId,
      'title': title.trim(),
      'objectKey': objectKey,
      'mimeType': mimeType,
      'fileSizeBytes': bytes.lengthInBytes,
      'sortOrder': sortOrder,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> setRadioTrackActive({
    required String id,
    required String title,
    required bool isActive,
    required int sortOrder,
  }) async {
    await initialize();
    await _api.put('/api/v1/admin/radio/tracks/$id', data: {
      'title': title,
      'isActive': isActive,
      'sortOrder': sortOrder,
    }, options: _authOptions);
  }

  Future<List<Map<String, dynamic>>> getRadioPrograms() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/radio/programs', options: _authOptions);
    final rows = (response.data as Map)['programs'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> createRadioProgram({
    required String channelId,
    required String title,
    required String hostName,
    required String description,
    required DateTime startsAt,
    required DateTime endsAt,
    required bool isPublished,
  }) async {
    await initialize();
    await _api.post('/api/v1/admin/radio/programs', data: {
      'channelId': channelId,
      'title': title,
      'hostName': hostName,
      'description': description,
      'startsAt': startsAt.toUtc().toIso8601String(),
      'endsAt': endsAt.toUtc().toIso8601String(),
      'isPublished': isPublished,
    }, options: _authOptions);
  }

  Future<Map<String, dynamic>> getAdminReferrals() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/referrals', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> saveReferralSettings({
    required bool enabled,
    required int referrerTokens,
    required int referredTokens,
    required int referrerFreeSpins,
    required int referredFreeSpins,
  }) async {
    await initialize();
    await _api.put('/api/v1/admin/referrals/settings', data: {
      'enabled': enabled,
      'referrerTokens': referrerTokens,
      'referredTokens': referredTokens,
      'referrerFreeSpins': referrerFreeSpins,
      'referredFreeSpins': referredFreeSpins,
    }, options: _authOptions);
  }

  Future<void> reviewReferral({required String id, required String action}) async {
    await initialize();
    await _api.post('/api/v1/admin/referrals/$id/review', data: {
      'action': action,
      'note': action == 'approve' ? 'تم التحقق من استيفاء شروط الإحالة.' : 'لم تستوفِ الإحالة شروط الأهلية.',
    }, options: _authOptions);
  }

  Future<List<Map<String, dynamic>>> getSubscriptionPlans() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/subscriptions/plans', options: _authOptions);
    final rows = (response.data as Map)['plans'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> saveSubscriptionPlan({
    String? id,
    required String code,
    required String title,
    required String description,
    required int durationDays,
    required int tokenPrice,
    required int freeSpins,
    required List<String> benefits,
    required bool isActive,
    String badgeKey = 'member',
    String badgeColor = '#7548E8',
    String commentStyle = 'standard',
    int discountPercent = 0,
    String profileFrameKey = 'none',
    String commentFrameKey = 'standard',
  }) async {
    await initialize();
    final data = {
      'code': code,
      'title': title,
      'description': description,
      'durationDays': durationDays,
      'tokenPrice': tokenPrice,
      'freeSpins': freeSpins,
      'benefits': benefits,
      'isActive': isActive,
      'badgeKey': badgeKey,
      'badgeColor': badgeColor,
      'commentStyle': commentStyle,
      'discountPercent': discountPercent,
      'profileFrameKey': profileFrameKey,
      'commentFrameKey': commentFrameKey,
    };
    try {
      if (id == null) {
        await _api.post('/api/v1/admin/subscriptions/plans', data: data, options: _authOptions);
      } else {
        await _api.put('/api/v1/admin/subscriptions/plans/$id', data: data, options: _authOptions);
      }
    } on DioException catch (error) {
      final response = error.response?.data;
      final code = response is Map ? response['error']?.toString() : null;
      final fields = response is Map && response['fields'] is List
          ? (response['fields'] as List).map((value) => value.toString()).toList()
          : <String>[];
      if (code == 'validation_error') {
        final labels = <String, String>{
          'code': 'رمز الباقة (حروف إنجليزية صغيرة وأرقام وشرطة سفلية، من حرفين إلى 60)',
          'title': 'اسم الباقة',
          'durationDays': 'المدة (من يوم إلى 3650)',
          'tokenPrice': 'السعر (عدد صحيح غير سالب)',
          'freeSpins': 'اللفات المجانية (من 0 إلى 100)',
          'benefits': 'المزايا (حتى 30 ميزة، 180 حرفاً لكل ميزة)',
          'badgeKey': 'مفتاح الشارة (حروف إنجليزية صغيرة وأرقام وشرطة، 2 إلى 40)',
          'badgeColor': 'لون الشارة بصيغة HEX مثل #7548E8',
          'commentStyle': 'أسلوب التعليق',
          'discountPercent': 'الخصم (من 0 إلى 90)',
          'profileFrameKey': 'إطار الصورة',
          'commentFrameKey': 'إطار التعليق',
          'isActive': 'حالة نشر الباقة',
          'id': 'معرّف الباقة',
        };
        final details = fields.map((field) => labels[field] ?? field).toList();
        throw Exception(details.isEmpty
            ? 'رفض الخادم بيانات الباقة. تحقق من رمز الباقة ولون الشارة والمدة والسعر والخصم.'
            : 'تعذر حفظ الباقة. تحقق من: ${details.join('، ')}.');
      }
      if (code == 'subscription_plan_code_exists') {
        throw Exception('رمز الباقة مستخدم مسبقاً. اختر رمزاً مختلفاً.');
      }
      throw Exception('تعذر حفظ الباقة (HTTP ${error.response?.statusCode ?? 'غير معروف'}). ${code ?? 'تحقق من البيانات وحاول مجدداً.'}');
    }
  }

  Future<Map<String, dynamic>> getAdminWheel() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/wheel', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> getWheelVersions() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/wheel/versions', options: _authOptions);
    final rows = (response.data as Map)['versions'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> createWheelVersion({
    required List<Map<String, dynamic>> segments,
    String? notes,
    bool publish = false,
    bool enabled = true,
    int tokenCost = 0,
    int dailyFreeSpins = 0,
  }) async {
    await initialize();
    final response = await _api.post('/api/v1/admin/wheel/versions', data: {
      'segments': segments,
      if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      'publish': publish,
      if (publish) 'enabled': enabled,
      if (publish) 'tokenCost': tokenCost,
      if (publish) 'dailyFreeSpins': dailyFreeSpins,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> saveWheelSettings({
    required bool enabled,
    required int tokenCost,
    required int dailyFreeSpins,
    required String? currentVersionId,
  }) async {
    await initialize();
    await _api.put('/api/v1/admin/wheel/settings', data: {
      'enabled': enabled,
      'tokenCost': tokenCost,
      'dailyFreeSpins': dailyFreeSpins,
      'currentVersionId': currentVersionId,
    }, options: _authOptions);
  }

  Future<List<Map<String, dynamic>>> getPrizeClaims() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/prize-claims', options: _authOptions);
    final rows = (response.data as Map)['claims'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> reviewPrizeClaim({required String id, required String action, String? deliveryReference}) async {
    await initialize();
    await _api.post('/api/v1/admin/prize-claims/$id/review', data: {
      'action': action,
      if (deliveryReference != null) 'deliveryReference': deliveryReference,
    }, options: _authOptions);
  }

  Future<List<Map<String, dynamic>>> getMarketProducts() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/market/products', options: _authOptions);
    final rows = (response.data as Map)['products'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> saveMarketProduct({
    String? id,
    required String code,
    required String title,
    required String description,
    required String imageUrl,
    required int tokenPrice,
    required int? stockTotal,
    required String fundingSource,
    required String sponsorName,
    required bool isActive,
  }) async {
    await initialize();
    final data = {
      'code': code,
      'title': title,
      'description': description,
      'imageUrl': imageUrl.trim().isEmpty ? null : imageUrl.trim(),
      'tokenPrice': tokenPrice,
      'stockTotal': stockTotal,
      'fundingSource': fundingSource,
      'sponsorName': sponsorName.trim().isEmpty ? null : sponsorName.trim(),
      'isActive': isActive,
    };
    if (id == null) {
      await _api.post('/api/v1/admin/market/products', data: data, options: _authOptions);
    } else {
      await _api.put('/api/v1/admin/market/products/$id', data: data, options: _authOptions);
    }
  }

  Future<List<Map<String, dynamic>>> getMarketOrders() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/market/orders', options: _authOptions);
    final rows = (response.data as Map)['orders'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> reviewMarketOrder({required String id, required String action, String? deliveryReference}) async {
    await initialize();
    await _api.post('/api/v1/admin/market/orders/$id/review', data: {
      'action': action,
      if (deliveryReference != null) 'deliveryReference': deliveryReference,
    }, options: _authOptions);
  }

  Future<Map<String, dynamic>> getAdminActivities() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/activities', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> createContest({required String title, required String description, required String status}) async {
    await initialize();
    await _api.post('/api/v1/admin/contests', data: {'title': title, 'description': description, 'status': status}, options: _authOptions);
  }

  Future<void> updateContestStatus({required String id, required String status}) async {
    await initialize();
    await _api.put('/api/v1/admin/contests/$id/status', data: {'status': status}, options: _authOptions);
  }

  Future<void> createQuiz({required String title, required String description, required int pointsReward, required List<Map<String, dynamic>> questions, required String status}) async {
    await initialize();
    await _api.post('/api/v1/admin/quizzes', data: {
      'title': title,
      'description': description,
      'pointsReward': pointsReward,
      'questions': questions,
      'status': status,
    }, options: _authOptions);
  }

  Future<void> updateQuizStatus({required String id, required String status}) async {
    await initialize();
    await _api.put('/api/v1/admin/quizzes/$id/status', data: {'status': status}, options: _authOptions);
  }

  Future<void> createTask({required String code, required String title, required String description, required String taskType, required int targetValue, required int rewardPoints, required bool isActive}) async {
    await initialize();
    await _api.post('/api/v1/admin/tasks', data: {
      'code': code,
      'title': title,
      'description': description,
      'taskType': taskType,
      'targetValue': targetValue,
      'rewardPoints': rewardPoints,
      'isActive': isActive,
    }, options: _authOptions);
  }

  Future<void> updateTaskActive({required String id, required bool isActive}) async {
    await initialize();
    await _api.put('/api/v1/admin/tasks/$id', data: {'isActive': isActive}, options: _authOptions);
  }

  Future<void> createGift({required String code, required String title, required String iconKey, required int tokenCost, required bool isActive}) async {
    await initialize();
    await _api.post('/api/v1/admin/gifts', data: {
      'code': code,
      'title': title,
      'iconKey': iconKey,
      'tokenCost': tokenCost,
      'isActive': isActive,
    }, options: _authOptions);
  }

  Future<void> updateGift({required String id, required String title, required String iconKey, required int tokenCost, required bool isActive}) async {
    await initialize();
    await _api.put('/api/v1/admin/gifts/$id', data: {
      'title': title,
      'iconKey': iconKey,
      'tokenCost': tokenCost,
      'isActive': isActive,
    }, options: _authOptions);
  }

  Future<List<Map<String, dynamic>>> searchUsers({String query = '', String? status}) async {
    await initialize();
    final response = await _api.get('/api/v1/admin/users', queryParameters: {
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (status != null && status.isNotEmpty) 'status': status,
    }, options: _authOptions);
    final rows = (response.data as Map)['users'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<int> resetCustomerPassword({required String userId, required String password, required String reason}) async {
    await initialize();
    final response = await _api.post('/api/v1/admin/users/$userId/reset-password', data: {
      'password': password,
      'reason': reason,
    }, options: _authOptions);
    return (response.data as Map)['revokedSessions'] as int? ?? 0;
  }

  Future<void> updateUserStatus({required String userId, required String status, required String reason}) async {
    await initialize();
    await _api.post('/api/v1/admin/users/$userId/status', data: {
      'status': status,
      'reason': reason,
    }, options: _authOptions);
  }

  Future<void> adjustUserTokens({required String userId, required int tokens, required String reason, required String idempotencyKey}) async {
    await initialize();
    await _api.post('/api/v1/admin/tokens/adjust', data: {
      'userId': userId,
      'tokens': tokens,
      'reason': reason,
      'idempotencyKey': idempotencyKey,
    }, options: _authOptions);
  }

  Future<Map<String, dynamic>> getFinanceSummary() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/finance/summary', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> signOut() async {
    if (_jwt != null) {
      try {
        await _auth.post('/logout', options: Options(headers: {'Authorization': 'Bearer $_jwt'}));
      } catch (_) { /* local sign-out still proceeds */ }
    }
    _jwt = null;
    _refreshToken = null;
    await _storage.delete(key: _jwtKey);
    await _storage.delete(key: _refreshKey);
  }

  bool get hasSession => _jwt != null && _refreshToken != null;
}
