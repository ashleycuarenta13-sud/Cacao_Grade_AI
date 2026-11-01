import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  // Brand palette
  static const brown950 = Color(0xFF1D0E09);
  static const brown900 = Color(0xFF29130C);
  static const brown800 = Color(0xFF3B1D12);
  static const brown700 = Color(0xFF59301E);

  static const cream = Color(0xFFFBF6EF);
  static const cream2 = Color(0xFFF2E8DB);
  static const gold = Color(0xFFE7B55F);

  static const violet = Color(0xFF7852A9);
  static const violetDark = Color(0xFF57357F);

  static const textBrown = Color(0xFF2A1A14);
  static const mutedBrown = Color(0xFF776B64);

  // Status colors
  static const red = Color(0xFFBD6257);
  static const green = Color(0xFF64895B);
  static const amber = Color(0xFFE4A52B);

  // Legacy aliases used by existing dashboard files.
  static const forest = brown800;
  static const forestLight = brown700;
  static const leaf = violet;
  static const dashGold = gold;
}

class Pal {
  final bool dark;

  const Pal(this.dark);

  factory Pal.of(BuildContext context) {
    return Pal(Theme.of(context).brightness == Brightness.dark);
  }

  Color get background => dark ? const Color(0xFF17110E) : AppColors.cream;

  Color get card => dark ? const Color(0xFF251A15) : Colors.white;

  Color get text => dark ? const Color(0xFFF6EDE4) : AppColors.textBrown;

  Color get muted => dark ? const Color(0xFFB7A79B) : AppColors.mutedBrown;

  Color get border => dark ? const Color(0xFF443127) : const Color(0xFFE9DED2);

  Color get soft => dark ? const Color(0xFF302119) : AppColors.cream2;

  Color get accent => dark ? AppColors.gold : AppColors.violet;

  Color get sidebar => dark ? AppColors.brown950 : AppColors.brown900;

  Color get hero => dark ? AppColors.brown900 : AppColors.brown800;
}

class AppTheme {
  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;

    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.violet,
      brightness: brightness,
      primary: dark ? AppColors.gold : AppColors.violet,
      secondary: AppColors.gold,
      surface: dark ? const Color(0xFF251A15) : Colors.white,
      error: AppColors.red,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );

    return base.copyWith(
      scaffoldBackgroundColor: dark ? const Color(0xFF17110E) : AppColors.cream,

      textTheme: GoogleFonts.dmSansTextTheme(base.textTheme).apply(
        bodyColor: dark ? const Color(0xFFF6EDE4) : AppColors.textBrown,
        displayColor: dark ? const Color(0xFFF6EDE4) : AppColors.textBrown,
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: dark ? const Color(0xFF251A15) : AppColors.cream,
        foregroundColor: dark ? AppColors.cream : AppColors.textBrown,
        elevation: 0,
        centerTitle: false,
      ),

      cardTheme: CardThemeData(
        color: dark ? const Color(0xFF251A15) : Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: dark ? const Color(0xFF443127) : const Color(0xFFE9DED2),
          ),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF302119) : Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  static ThemeData get light => _build(Brightness.light);

  static ThemeData get dark => _build(Brightness.dark);
}
