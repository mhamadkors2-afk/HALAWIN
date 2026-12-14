import 'package:flutter_test/flutter_test.dart';
import 'package:halawin_admin/main.dart';

void main() {
  testWidgets('Admin app shows branded sign-in gate', (tester) async {
    await tester.pumpWidget(const HalawinAdminApp());
    await tester.pumpAndSettle();
    expect(find.text('HALAWIN'), findsOneWidget);
  });
}
