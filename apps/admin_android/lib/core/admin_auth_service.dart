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

  Future<Map<String, dynamic>> getDashboard() async {
    await initialize();
    final response = await _api.get('/api/v1/admin/dashboard', options: _authOptions);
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
