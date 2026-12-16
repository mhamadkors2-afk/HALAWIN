import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';

class SupabaseAuthService {
  static const _tokenKey = 'halawin_customer_session';
  static const _secureStorage = FlutterSecureStorage();
  Dio? _apiDio;
  String? _token;
  final SupabaseClient _realtime = SupabaseClient(AppConfig.supabaseUrl, AppConfig.supabasePublishableKey);
  RealtimeChannel? _liveRoomCommentsChannel;

  Future<void> initialize() async {
    if (_apiDio != null) return;
    _token = await _secureStorage.read(key: _tokenKey);
    _apiDio = Dio(BaseOptions(
      baseUrl: '${AppConfig.apiBaseUrl}/',
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 25),
      headers: {'Content-Type': 'application/json'},
    ))..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      options.path = options.path.replaceFirst(RegExp(r'^/+'), '');
      handler.next(options);
    }));
  }

  Options get _authOptions => Options(
    headers: _token == null ? const {} : {'Authorization': 'Bearer $_token'},
  );

  Future<void> _saveToken(dynamic data) async {
    if (data is! Map || data['token'] is! String || (data['token'] as String).isEmpty) {
      throw StateError('لم يستلم التطبيق رمز جلسة صالحاً من الخادم.');
    }
    _token = data['token'] as String;
    await _secureStorage.write(key: _tokenKey, value: _token);
  }

  /// Safe transport probe: never sends credentials or user identifiers.
  Future<String> probeApi() async {
    await initialize();
    try {
      final response = await _apiDio!.get('/health');
      final data = response.data;
      final service = data is Map ? data['service'] : null;
      return 'فحص الاتصال نجح (HTTP ${response.statusCode})'
          '${service == 'halawin-api' ? '؛ وصلنا إلى خادم HALAWIN.' : '.'}';
    } on DioException catch (error) {
      return 'فشل فحص الاتصال: ${error.type.name}'
          '${error.error == null ? '' : ' / ${error.error.runtimeType}'}';
    } catch (error) {
      return 'فشل فحص الاتصال: ${error.runtimeType}';
    }
  }

  Future<void> signUp({required String phone, required String password, String? referralCode}) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/auth/register', data: {
      'phone': phone.trim(),
      'password': password,
      if (referralCode != null && referralCode.trim().isNotEmpty) 'referralCode': referralCode.trim(),
    });
    await _saveToken(response.data);
  }

  Future<void> signIn({required String phone, required String password}) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/auth/login', data: {
      'phone': phone.trim(),
      'password': password,
    });
    await _saveToken(response.data);
  }

  Future<Map<String, dynamic>?> getSession() async {
    await initialize();
    if (_token == null) return null;
    try {
      final response = await _apiDio!.get('/api/v1/auth/session', options: _authOptions);
      final data = Map<String, dynamic>.from(response.data as Map);
      final user = data['user'];
      return user is Map ? {'user': Map<String, dynamic>.from(user)} : null;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 || error.response?.statusCode == 404) {
        await _clearToken();
        return null;
      }
      rethrow;
    }
  }

  Future<void> completeOnboarding({
    required String firstName,
    required String middleName,
    required String lastName,
    required String birthDate,
    required String gender,
  }) async {
    await initialize();
    await _apiDio!.post('/api/v1/me/onboarding', data: {
      'firstName': firstName,
      'middleName': middleName,
      'lastName': lastName,
      'birthDate': birthDate,
      'gender': gender,
    }, options: _authOptions);
  }

  Future<Map<String, dynamic>> getCurrentUser() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/me', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> updateMyProfile({required String displayName}) async {
    await initialize();
    final response = await _apiDio!.put('/api/v1/me/profile', data: {
      'displayName': displayName.trim(),
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getPublicOverview() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/public/overview');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getEconomyBalances() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/economy/balances', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> getEconomyTransactions() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/economy/transactions',
      queryParameters: {'limit': 20}, options: _authOptions);
    final data = response.data as Map;
    final rows = data['transactions'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> getWheel() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/wheel', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> spinWheel({required String idempotencyKey}) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/wheel/spin',
      data: {'idempotencyKey': idempotencyKey}, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> getWheelHistory() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/wheel/history', options: _authOptions);
    final rows = (response.data as Map)['spins'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String,dynamic>.from(row)).toList();
  }

  Future<List<Map<String, dynamic>>> getPrizeClaims() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/prizes/claims', options: _authOptions);
    final rows = (response.data as Map)['claims'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String,dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> getSubscriptions() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/subscriptions', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> subscribeToPlan({
    required String planCode,
    required String idempotencyKey,
  }) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/subscriptions/subscribe', data: {
      'planCode': planCode,
      'idempotencyKey': idempotencyKey,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getMyReferrals() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/referrals/me', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getTopupSettings() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/economy/topups/settings', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> createTopup({
    required String mode,
    required String value,
    required String transferReference,
    String? note,
  }) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/economy/topups', data: {
      'mode': mode,
      if (mode == 'tokens') 'tokens': value,
      if (mode == 'amount') 'amountSyp': value,
      'transferReference': transferReference,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> convertWalletToTokens({
    required String amountSyp,
    required String idempotencyKey,
  }) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/economy/wallet/convert', data: {
      'amountSyp': amountSyp,
      'idempotencyKey': idempotencyKey,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> getTopupOrders() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/economy/topups', options: _authOptions);
    final rows = (response.data as Map)['orders'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> getMarketplace() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/marketplace', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> placeMarketplaceOrder({
    required String productId,
    required int quantity,
    required String idempotencyKey,
  }) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/marketplace/orders', data: {
      'productId': productId,
      'quantity': quantity,
      'idempotencyKey': idempotencyKey,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> getMarketplaceOrders() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/marketplace/orders', options: _authOptions);
    final rows = (response.data as Map)['orders'];
    if (rows is! List) return [];
    return rows.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<Map<String, dynamic>> getActivities() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/activities', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getQuiz(String id) async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/quizzes/$id', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> submitQuiz({required String id, required List<Map<String, dynamic>> answers}) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/quizzes/$id/attempt', data: {'answers': answers}, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> enterContest(String id) async {
    await initialize();
    await _apiDio!.post('/api/v1/contests/$id/enter', options: _authOptions);
  }

  Future<Map<String, dynamic>> claimTask(String id) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/tasks/$id/claim', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> sendLiveGift({required String giftCode, required int quantity, required String idempotencyKey}) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/live-room/gifts', data: {
      'giftCode': giftCode,
      'quantity': quantity,
      'idempotencyKey': idempotencyKey,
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

  Future<Map<String, dynamic>> getLiveRoom() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/live-room', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getLiveRoomAudioIceServers() async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/live-room/audio/ice-servers', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> subscribeLiveRoomAudio() async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/live-room/audio/subscribe', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> renegotiateLiveRoomAudio({
    required String sessionToken,
    required String sdp,
  }) async {
    await initialize();
    await _apiDio!.put('/api/v1/live-room/audio/renegotiate', data: {
      'sessionToken': sessionToken,
      'sessionDescription': {'type': 'answer', 'sdp': sdp},
    }, options: _authOptions);
  }

  Future<Map<String, dynamic>> getLiveRoomSignals({int? afterId}) async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/live-room/signals', queryParameters: {
      if (afterId != null) 'afterId': afterId,
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> sendLiveRoomSignal({required String eventType, String? targetId, Map<String, dynamic> payload = const {}}) async {
    await initialize();
    await _apiDio!.post('/api/v1/live-room/signals', data: {
      'eventType': eventType,
      'targetId': targetId,
      'payload': payload,
    }, options: _authOptions);
  }

  Future<Map<String, dynamic>> postLiveComment(String body) async {
    await initialize();
    final response = await _apiDio!.post('/api/v1/live-room/comments',
      data: {'body': body}, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> sendLiveReaction(String reactionCode) async {
    await initialize();
    await _apiDio!.post('/api/v1/live-room/reactions', data: {'reactionCode': reactionCode}, options: _authOptions);
  }

  Future<Map<String, dynamic>> getNotifications({int afterId = 0}) async {
    await initialize();
    final response = await _apiDio!.get('/api/v1/notifications',
      queryParameters: {'afterId': afterId}, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<void> markNotificationRead(int id) async {
    await initialize();
    await _apiDio!.post('/api/v1/notifications/$id/read', options: _authOptions);
  }

  Future<void> signOut() async {
    await initialize();
    try {
      if (_token != null) {
        await _apiDio!.post('/api/v1/auth/logout', options: _authOptions);
      }
    } finally {
      await _clearToken();
    }
  }

  Future<void> _clearToken() async {
    _token = null;
    await _secureStorage.delete(key: _tokenKey);
  }
}
