import 'package:flutter/material.dart';
import 'core/admin_auth_service.dart';
import 'features/admin_gate.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HalawinAdminApp());
}

class HalawinAdminApp extends StatelessWidget {
  const HalawinAdminApp({super.key});

  static const midnight = Color(0xFF17152F);
  static const purple = Color(0xFF7548E8);
  static const gold = Color(0xFFFFB547);
  static const teal = Color(0xFF21D4C2);

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: purple,
      primary: purple,
      secondary: gold,
      tertiary: teal,
      brightness: Brightness.light,
    );
    final darkScheme = ColorScheme.fromSeed(
      seedColor: purple,
      primary: const Color(0xFFA58AFF),
      secondary: gold,
      tertiary: teal,
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: 'HALAWIN Admin',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF6F5FB),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: midnight,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFFE8E5F0)),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: const Color(0xFF11101B),
        cardTheme: CardThemeData(
          elevation: 0,
          color: const Color(0xFF1B1930),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF34304D)),
          ),
        ),
      ),
      home: AdminGate(auth: AdminAuthService()),
    );
  }
}
