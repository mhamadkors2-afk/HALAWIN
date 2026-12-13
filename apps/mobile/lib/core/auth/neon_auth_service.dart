import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:path_provider/path_provider.dart';

import '../config/app_config.dart';

class NeonAuthService {
  Dio? _authDio;
  Dio? _apiDio;
  PersistCookieJar? _cookieJar;

  Future<void> initialize() async {
    if (_authDio != null) return;

    final directory = await getApplicationDocumentsDirectory();
    _cookieJar = PersistCookieJar(
      storage: FileStorage('${directory.path}/halawin_auth_cookies'),
    );

    final authUri = Uri.parse(AppConfig.authBaseUrl);
    if (!authUri.hasScheme || authUri.host.isEmpty) {
      throw StateError('HALAWIN_AUTH_URL must be an absolute URL');
    }
    final authBase = AppConfig.authBaseUrl.endsWith('/')
        ? AppConfig.authBaseUrl
        : '${AppConfig.authBaseUrl}/';

    // Native Android requests do not receive a browser Origin header automatically.
    // Better Auth needs Origin to resolve relative callback URLs safely.
    _authDio = Dio(BaseOptions(
      baseUrl: authBase,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: {
        'Content-Type': 'application/json',
        'Origin': authUri.origin,
      },
    ))..interceptors.add(CookieManager(_cookieJar!));

    if (AppConfig.apiBaseUrl.isNotEmpty) {
      _apiDio = Dio(BaseOptions(
        baseUrl: AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        headers: {'Content-Type': 'application/json'},
      ));
    }
  }

  Future<void> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    await initialize();
    await _authDio!.post('sign-up/email', data: {
      'name': name.trim(),
      'email': email.trim(),
      'password': password,
    });
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    await initialize();
    await _authDio!.post('sign-in/email', data: {
      'email': email.trim(),
      'password': password,
      'rememberMe': true,
    });
  }

  Future<void> sendVerificationOtp(String email) async {
    await initialize();
    await _authDio!.post('email-otp/send-verification-otp', data: {
      'email': email.trim(),
      'type': 'email-verification',
    });
  }

  Future<void> verifyEmailOtp({
    required String email,
    required String otp,
  }) async {
    await initialize();
    await _authDio!.post('email-otp/verify-email', data: {
      'email': email.trim(),
      'otp': otp.trim(),
    });
  }

  Future<Map<String, dynamic>?> getSession() async {
    await initialize();
    final response = await _authDio!.get('get-session');
    if (response.data == null) return null;
    if (response.data is Map<String, dynamic>) {
      return response.data as Map<String, dynamic>;
    }
    return null;
  }

  Future<String> getJwt() async {
    await initialize();
    final response = await _authDio!.get('token');
    final data = response.data;
    final token = data is Map ? data['token'] : null;
    if (token is! String || token.isEmpty) {
      throw StateError('Neon Auth did not return a JWT');
    }
    return token;
  }

  Future<void> claimFirstOwner() async {
    if (_apiDio == null) return;
    final jwt = await getJwt();
    await _apiDio!.post(
      '/api/v1/admin/bootstrap/claim-first-owner',
      options: Options(headers: {'Authorization': 'Bearer $jwt'}),
    );
  }

  Future<Map<String, dynamic>> getCurrentUser() async {
    if (_apiDio == null) {
      throw StateError('HALAWIN API URL is not configured');
    }
    final jwt = await getJwt();
    final response = await _apiDio!.get(
      '/api/v1/me',
      options: Options(headers: {'Authorization': 'Bearer $jwt'}),
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getPublicOverview() async {
    if (_apiDio == null) {
      throw StateError('HALAWIN API URL is not configured');
    }
    final response = await _apiDio!.get('/api/v1/public/overview');
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> getEconomyBalances() async {
    if (_apiDio == null) {
      throw StateError('HALAWIN API URL is not configured');
    }
    final jwt = await getJwt();
    final response = await _apiDio!.get(
      '/api/v1/economy/balances',
      options: Options(headers: {'Authorization': 'Bearer $jwt'}),
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<List<Map<String, dynamic>>> getEconomyTransactions() async {
    if (_apiDio == null) {
      throw StateError('HALAWIN API URL is not configured');
    }
    final jwt = await getJwt();
    final response = await _apiDio!.get(
      '/api/v1/economy/transactions',
      queryParameters: {'limit': 20},
      options: Options(headers: {'Authorization': 'Bearer $jwt'}),
    );
    final data = response.data as Map;
    final rows = data['transactions'];
    if (rows is! List) return [];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<void> signOut() async {
    await initialize();
    try {
      await _authDio!.post('sign-out');
    } finally {
      await _cookieJar?.deleteAll();
    }
  }
}
