import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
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
  static const lightBackground = Color(0xFFF4F3FA);
  static const darkBackground = Color(0xFF100F1B);
  static const darkSurface = Color(0xFF1B1930);

  TextTheme _arabic(TextTheme base) => GoogleFonts.ibmPlexSansArabicTextTheme(base).copyWith(
    displayLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.displayLarge, fontWeight: FontWeight.w800),
    displayMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.displayMedium, fontWeight: FontWeight.w800),
    headlineLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.headlineLarge, fontWeight: FontWeight.w800),
    headlineMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.headlineMedium, fontWeight: FontWeight.w800),
    titleLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.titleLarge, fontWeight: FontWeight.w800),
    titleMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.titleMedium, fontWeight: FontWeight.w700),
    bodyLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.bodyLarge, height: 1.5),
    bodyMedium: GoogleFonts.ibmPlexSansArabic(textStyle: base.bodyMedium, height: 1.45),
    labelLarge: GoogleFonts.ibmPlexSansArabic(textStyle: base.labelLarge, fontWeight: FontWeight.w700),
  );

  ThemeData _lightTheme() {
    final base = ThemeData.light(useMaterial3: true);
    final scheme = ColorScheme.fromSeed(
      seedColor: purple, brightness: Brightness.light,
      primary: purple, secondary: gold, tertiary: teal, surface: Colors.white,
    );
    return base.copyWith(
      colorScheme: scheme,
      textTheme: _arabic(base.textTheme),
      scaffoldBackgroundColor: lightBackground,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent, foregroundColor: midnight,
        centerTitle: false, elevation: 0, surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 3, shadowColor: midnight.withValues(alpha: .09),
        color: Colors.white, margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFFE8E5F0)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xFFFAF9FD),
        contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFE5E1EF)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: teal, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: purple, foregroundColor: Colors.white,
          elevation: 3, shadowColor: purple.withValues(alpha: .25),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: teal.withValues(alpha: .18),
        backgroundColor: Colors.white, elevation: 10,
      ),
    );
  }

  ThemeData _darkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    final scheme = ColorScheme.fromSeed(
      seedColor: purple, brightness: Brightness.dark,
      primary: const Color(0xFFA58AFF), secondary: gold,
      tertiary: teal, surface: darkSurface,
    );
    return base.copyWith(
      colorScheme: scheme,
      textTheme: _arabic(base.textTheme),
      scaffoldBackgroundColor: darkBackground,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Color(0xFFF4F1FF),
        elevation: 0, surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        elevation: 4, shadowColor: Colors.black.withValues(alpha: .28),
        color: darkSurface, margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF34304D)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: const Color(0xFF211E38),
        contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFF34304D)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: teal, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: purple, foregroundColor: Colors.white,
          elevation: 3, shadowColor: purple.withValues(alpha: .3),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        indicatorColor: teal.withValues(alpha: .18),
        backgroundColor: darkSurface, elevation: 12,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'HALAWIN Admin',
    debugShowCheckedModeBanner: false,
    themeMode: ThemeMode.system,
    theme: _lightTheme(),
    darkTheme: _darkTheme(),
    home: AdminGate(auth: AdminAuthService()),
  );
}
