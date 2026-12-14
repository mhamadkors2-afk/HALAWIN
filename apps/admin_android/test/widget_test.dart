import 'package:flutter_test/flutter_test.dart';
import 'package:halawin_admin/core/admin_auth_service.dart';

void main() {
  test('Admin API endpoint uses HTTPS', () {
    expect(AdminAuthService.apiBaseUrl, startsWith('https://'));
  });
}
