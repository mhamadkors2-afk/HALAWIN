import 'package:flutter/material.dart';

import 'core/auth/neon_auth_service.dart';
import 'features/auth/auth_gate.dart';

void main() {
  runApp(HalawinApp(authService: NeonAuthService()));
}

class HalawinApp extends StatelessWidget {
  const HalawinApp({super.key, required this.authService});

  final NeonAuthService authService;

  static const Color plum = Color(0xFF81245F);
  static const Color ivory = Color(0xFFFFFBF6);
  static const Color gold = Color(0xFFC69A45);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HALAWIN',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: ivory,
        colorScheme: ColorScheme.fromSeed(
          seedColor: plum,
          primary: plum,
          secondary: gold,
          surface: Colors.white,
        ),
      ),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: AuthGate(authService: authService),
      ),
    );
  }
}
