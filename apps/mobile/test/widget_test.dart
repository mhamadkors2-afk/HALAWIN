import 'package:flutter_test/flutter_test.dart';
import 'package:halawin/main.dart';

void main() {
  testWidgets('renders the HALAWIN Arabic home screen', (tester) async {
    await tester.pumpWidget(const HalawinApp());

    expect(find.text('HALAWIN'), findsOneWidget);
    expect(find.text('عالمك للترفيه والجوائز'), findsOneWidget);
    expect(find.text('المسابقات'), findsOneWidget);
  });
}
