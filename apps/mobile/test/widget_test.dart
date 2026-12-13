import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halawin/features/home/home_screen.dart';

void main() {
  testWidgets('renders the HALAWIN Arabic home screen', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: HomeScreen(),
        ),
      ),
    );

    expect(find.text('HALAWIN'), findsOneWidget);
    expect(find.text('عالمك للترفيه والجوائز'), findsOneWidget);
    expect(find.text('المسابقات'), findsOneWidget);
  });
}
