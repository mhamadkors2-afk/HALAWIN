import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AdminAuthService {
  static const authBaseUrl = 'https://ep-cool-hat-bgt0spae.neonauth.c-9.eu-central-1.aws.neon.tech/halawin/auth';
  static const apiBaseUrl = 'https://br-cold-king-bgfpvel2-halawinapi.compute.c-9.eu-central-1.aws.neon.tech';
  static const _cookieKey = 'halawin_admin_auth_cookie';
  static const _jwtKey = 'halawin_admin_jwt';
  static const _storage = FlutterSecureStorage();

  final Dio _auth = Dio(BaseOptions(
    baseUrl: authBaseUrl,
    connectTimeout: const Duration(seconds: 15),
    receiveTimeout: const Duration(seconds: 20),
    headers: {'Content-Type': 'application/json'},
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
      data: {'email': email.trim(), 'password': password},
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
    await _api.post('/api/v1/admin/bootstrap/claim-first-owner', options: _authOptions)
        .catchError((_) => Response(
          requestOptions: RequestOptions(path: '/api/v1/admin/bootstrap/claim-first-owner'),
          statusCode: 409,
        ));
    await verifyAdmin();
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

  Future<Map<String, dynamic>> saveLiveRoom({
    required String title,
    required String description,
    required String status,
    required bool adminOnlyPublish,
    required String streamUrl,
  }) async {
    await initialize();
    final response = await _api.put('/api/v1/admin/live-room', data: {
      'title': title,
      'description': description,
      'status': status,
      'adminOnlyPublish': adminOnlyPublish,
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

  Future<void> signOut() async {
    _cookie = null;
    _jwt = null;
    await _storage.delete(key: _cookieKey);
    await _storage.delete(key: _jwtKey);
  }

  bool get hasSession => _jwt != null;
}
