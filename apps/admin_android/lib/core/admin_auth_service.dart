import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AdminAuthService {
  static const authBaseUrl = 'https://ep-cool-hat-bgt0spae.neonauth.c-9.eu-central-1.aws.neon.tech/halawin/auth';
  static const apiBaseUrl = 'https://br-cold-king-bgfpvel2-halawinapi.compute.c-9.eu-central-1.aws.neon.tech';
  static const authOrigin = 'https://ep-cool-hat-bgt0spae.neonauth.c-9.eu-central-1.aws.neon.tech';
  static const _cookieKey = 'halawin_admin_auth_cookie';
  static const _jwtKey = 'halawin_admin_jwt';
  static const _storage = FlutterSecureStorage();

  final Dio _auth = Dio(BaseOptions(
    baseUrl: authBaseUrl,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
    headers: {
      'Content-Type': 'application/json',
      'Origin': authOrigin,
    },
  ));
  final Dio _api = Dio(BaseOptions(
    baseUrl: apiBaseUrl,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 25),
    headers: {'Content-Type': 'application/json'},
  ));

  String? _cookie;
  String? _jwt;

  Future<void> initialize() async {
    _cookie ??= await _storage.read(key: _cookieKey);
    _jwt ??= await _storage.read(key: _jwtKey);
  }

  Future<void> signIn({required String email, required String password}) async {
    await initialize();
    final response = await _auth.post(
      '/sign-in/email',
      data: {'email': email.trim(), 'password': password, 'callbackURL': authBaseUrl},
      options: Options(validateStatus: (status) => status != null && status < 500),
    );
    if (response.statusCode == null || response.statusCode! >= 400) {
      final data = response.data;
      final message = data is Map ? (data['message'] ?? data['error']) : null;
      throw Exception(message?.toString() ?? 'تعذر تسجيل الدخول. تحقق من البريد وكلمة المرور.');
    }
    final setCookies = response.headers.map['set-cookie'] ?? [];
    if (setCookies.isNotEmpty) {
      _cookie = setCookies.map((value) => value.split(';').first).join('; ');
      await _storage.write(key: _cookieKey, value: _cookie);
    }
    await _loadJwt();
    // The configured, verified owner may claim the first super-admin role exactly once.
    final bootstrap = await _api.post(
      '/api/v1/admin/bootstrap/claim-first-owner',
      options: Options(
        headers: _jwt == null ? const {} : {'Authorization': 'Bearer $_jwt'},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
    if (bootstrap.statusCode == 403) {
      final code = bootstrap.data is Map ? bootstrap.data['error']?.toString() : null;
      if (code == 'owner_identity_not_verified') {
        throw Exception('يجب تأكيد البريد الإلكتروني قبل تفعيل صلاحية المالك.');
      }
      throw Exception('رفض الخادم تفعيل صلاحية المالك: ${code ?? 'forbidden'}');
    }
    if (bootstrap.statusCode == 409) {
      final code = bootstrap.data is Map ? bootstrap.data['error']?.toString() : null;
      if (code != 'first_owner_already_claimed') {
        throw Exception('تعذر تفعيل المالك: ${code ?? 'conflict'}');
      }
    } else if (bootstrap.statusCode == null || bootstrap.statusCode! >= 400) {
      throw Exception('تعذر الاتصال بخدمة تفعيل المالك.');
    }
    await verifyAdmin();
  }

  Future<void> signUpOwner({required String email, required String password}) async {
    await initialize();
    final response = await _auth.post(
      '/sign-up/email',
      data: {'email': email.trim(), 'password': password, 'name': 'HALAWIN Owner', 'callbackURL': authBaseUrl},
      options: Options(validateStatus: (status) => status != null && status < 500),
    );
    if (response.statusCode == null || response.statusCode! >= 400) {
      final data = response.data;
      final message = data is Map ? (data['message'] ?? data['error']) : null;
      throw Exception(message?.toString() ?? 'تعذر إنشاء حساب المالك.');
    }
    // Managed Auth is configured to send an email verification OTP on signup.
  }

  Future<void> verifyOwnerEmail({required String email, required String otp}) async {
    await initialize();
    final response = await _auth.post(
      '/email-otp/verify-email',
      data: {'email': email.trim(), 'otp': otp.trim(), 'callbackURL': authBaseUrl},
      options: Options(validateStatus: (status) => status != null && status < 500),
    );
    if (response.statusCode == null || response.statusCode! >= 400) {
      final data = response.data;
      final message = data is Map ? (data['message'] ?? data['error']) : null;
      throw Exception(message?.toString() ?? 'رمز التحقق غير صحيح أو منتهي الصلاحية.');
    }
    final setCookies = response.headers.map['set-cookie'] ?? [];
    if (setCookies.isNotEmpty) {
      _cookie = setCookies.map((value) => value.split(';').first).join('; ');
      await _storage.write(key: _cookieKey, value: _cookie);
    }
    // OTP verification confirms the email but does not guarantee an authenticated
    // admin session. The UI must perform a normal email/password sign-in next;
    // signIn() obtains the session JWT, claims the first-owner role, and verifies access.
  }

  Future<void> _loadJwt() async {
    if (_cookie == null || _cookie!.isEmpty) {
      throw Exception('لم يستلم التطبيق جلسة مصادقة صالحة من Neon Auth.');
    }
    final response = await _auth.get(
      '/token',
      options: Options(headers: {'Cookie': _cookie}),
    );
    final data = response.data;
    final token = data is Map ? (data['token'] ?? data['jwt']) : null;
    if (token is! String || token.isEmpty) {
      throw Exception('لم يتمكن التطبيق من استخراج رمز الجلسة الإداري.');
    }
    _jwt = token;
    await _storage.write(key: _jwtKey, value: token);
  }

  Options get _authOptions => Options(
    headers: _jwt == null ? const {} : {'Authorization': 'Bearer $_jwt'},
  );

  Future<Map<String, dynamic>> verifyAdmin() async {
    await initialize();
    if (_jwt == null) throw Exception('انتهت جلسة الإدارة. سجل الدخول مجدداً.');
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

  Future<Map<String, dynamic>> getLiveRoom() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/live-room', options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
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
    }, options: _authOptions);
    return Map<String, dynamic>.from(response.data as Map);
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
    if (id == null) {
      await _api.post('/api/v1/admin/radio/channels', data: data, options: _authOptions);
    } else {
      await _api.put('/api/v1/admin/radio/channels/$id', data: data, options: _authOptions);
    }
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
    };
    if (id == null) {
      await _api.post('/api/v1/admin/subscriptions/plans', data: data, options: _authOptions);
    } else {
      await _api.put('/api/v1/admin/subscriptions/plans/$id', data: data, options: _authOptions);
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
    _cookie = null;
    _jwt = null;
    await _storage.delete(key: _cookieKey);
    await _storage.delete(key: _jwtKey);
  }

  bool get hasSession => _jwt != null;
}
