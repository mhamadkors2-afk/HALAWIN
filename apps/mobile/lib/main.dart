import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/auth/supabase_auth_service.dart';
import 'features/auth/auth_gate.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(HalawinApp(authService: SupabaseAuthService()));
}

class HalawinApp extends StatelessWidget {
  const HalawinApp({super.key, required this.authService});
  final SupabaseAuthService authService;

  static const Color midnight = Color(0xFF17152F);
  static const Color purple = Color(0xFF7548E8);
  static const Color gold = Color(0xFFFFB547);
  static const Color teal = Color(0xFF21D4C2);
  static const Color lightBackground = Color(0xFFF4F3FA);
  static const Color darkBackground = Color(0xFF100F1B);
  static const Color darkSurface = Color(0xFF1B1930);

  TextTheme _arabicTextTheme(TextTheme base) =>
      GoogleFonts.ibmPlexSansArabicTextTheme(base).copyWith(
        displayLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.displayLarge, fontWeight: FontWeight.w800),
        displayMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.displayMedium, fontWeight: FontWeight.w800),
        headlineLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.headlineLarge, fontWeight: FontWeight.w800),
        headlineMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.headlineMedium, fontWeight: FontWeight.w700),
        titleLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.titleLarge, fontWeight: FontWeight.w700),
        titleMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.titleMedium, fontWeight: FontWeight.w600),
        bodyLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.bodyLarge, height: 1.55),
        bodyMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.bodyMedium, height: 1.5),
        labelLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.labelLarge, fontWeight: FontWeight.w700),
      );

  ThemeData _lightTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: purple, brightness: Brightness.light, primary: purple,
      secondary: gold, tertiary: teal, surface: Colors.white,
    );
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      colorScheme: scheme,
      textTheme: _arabicTextTheme(base.textTheme),
      scaffoldBackgroundColor: lightBackground,
      cardTheme: CardThemeData(
        color: Colors.white, elevation: 3,
        shadowColor: midnight.withValues(alpha: .09), margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFE9E6F2)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent, foregroundColor: midnight,
        elevation: 0, centerTitle: false, surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white, indicatorColor: teal.withValues(alpha: .17),
        elevation: 12, shadowColor: midnight.withValues(alpha: .10),
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xFFFAF9FD),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFFE4E0EF)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFFE4E0EF)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: teal, width: 1.7),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: purple, foregroundColor: Colors.white, elevation: 4,
          shadowColor: purple.withValues(alpha: .28),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: purple, side: const BorderSide(color: teal, width: 1.2),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
      ),
    );
  }

  ThemeData _darkTheme() {
    final scheme = ColorScheme.fromSeed(
      seedColor: purple, brightness: Brightness.dark,
      primary: const Color(0xFFA58AFF), secondary: gold,
      tertiary: teal, surface: darkSurface,
    );
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      colorScheme: scheme,
      textTheme: _arabicTextTheme(base.textTheme),
      scaffoldBackgroundColor: darkBackground,
      cardTheme: CardThemeData(
        color: darkSurface, elevation: 4,
        shadowColor: Colors.black.withValues(alpha: .28), margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFF34304D)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Color(0xFFF4F1FF),
        elevation: 0, surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: darkSurface, indicatorColor: teal.withValues(alpha: .18),
        elevation: 14,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xFF211E38),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFF34304D)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFF34304D)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: teal, width: 1.7),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: purple, foregroundColor: Colors.white, elevation: 4,
          shadowColor: purple.withValues(alpha: .35),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'HALAWIN',
    debugShowCheckedModeBanner: false,
    themeMode: ThemeMode.system,
    theme: _lightTheme(),
    darkTheme: _darkTheme(),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: AuthGate(authService: authService),
    ),
  );
}
