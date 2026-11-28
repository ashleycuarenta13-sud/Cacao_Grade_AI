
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
  static const mutedBrown = Color(0xFF594338);

  // True dark palette
  static const darkBackground = Color(0xFF101010);
  static const darkSurface = Color(0xFF1B1B1B);
  static const darkCard = Color(0xFF222222);
  static const darkBorder = Color(0xFF353535);
  static const darkMuted = Color(0xFFAAAAAA);
  static const darkText = Color(0xFFF5F5F5);

  // Status colors
  static const red = Color(0xFFBD6257);
  static const green = Color(0xFF64895B);
  static const amber = Color(0xFFE4A52B);

  // Legacy aliases
  static const forest = brown800;
  static const forestLight = brown700;
  static const leaf = violet;
  static const dashGold = gold;
}

class Pal {
  final bool dark;
  final bool cocoa;

  const Pal(this.dark, {this.cocoa = false});

  factory Pal.of(BuildContext context) {
    final palette = Theme.of(context).extension<AppPalette>();

    if (palette != null) {
      return Pal(palette.dark, cocoa: palette.cocoa);
    }

    return Pal(
      Theme.of(context).brightness == Brightness.dark,
    );
  }

  Color get background => dark
      ? AppColors.darkBackground
      : cocoa
          ? AppColors.brown950
          : AppColors.cream;

  Color get card => dark
      ? AppColors.darkCard
      : cocoa
          ? AppColors.brown900
          : AppColors.cream2;

  Color get text => dark
      ? AppColors.darkText
      : cocoa
          ? AppColors.cream
          : AppColors.textBrown;

  Color get muted => dark
      ? AppColors.darkMuted
      : cocoa
          ? const Color(0xFFD2BCA8)
          : AppColors.mutedBrown;

  Color get border => dark
      ? AppColors.darkBorder
      : cocoa
          ? AppColors.brown800
          : const Color(0xFFD8C5B4);

  Color get soft => dark
      ? AppColors.darkSurface
      : cocoa
          ? AppColors.brown800
          : AppColors.cream2;

  Color get accent => cocoa
      ? AppColors.gold
      : dark
          ? AppColors.gold
          : AppColors.violet;

  // Fixed original dark brown sidebar
  Color get sidebar => AppColors.brown900;

  Color get hero => dark
      ? AppColors.darkSurface
      : cocoa
          ? AppColors.brown800
          : AppColors.cream2;
}

class AppPalette extends ThemeExtension<AppPalette> {
  final bool dark;
  final bool cocoa;

  const AppPalette({
    required this.dark,
    required this.cocoa,
  });

  @override
  AppPalette copyWith({
    bool? dark,
    bool? cocoa,
  }) {
    return AppPalette(
      dark: dark ?? this.dark,
      cocoa: cocoa ?? this.cocoa,
    );
  }

  @override
  AppPalette lerp(
    ThemeExtension<AppPalette>? other,
    double t,
  ) {
    if (other is! AppPalette) return this;

    return AppPalette(
      dark: t < 0.5 ? dark : other.dark,
      cocoa: t < 0.5 ? cocoa : other.cocoa,
    );
  }
}

class AppTheme {
  static ThemeData _build(
    Brightness brightness, {
    bool cocoa = false,
  }) {
    final dark = brightness == Brightness.dark && !cocoa;

    final background = dark
        ? AppColors.darkBackground
        : cocoa
            ? AppColors.brown950
            : AppColors.cream;

    final surface = dark
        ? AppColors.darkSurface
        : cocoa
            ? AppColors.brown900
            : AppColors.cream2;

    final card = dark
        ? AppColors.darkCard
        : cocoa
            ? AppColors.brown900
            : AppColors.cream2;

    final textColor = dark
        ? AppColors.darkText
        : cocoa
            ? AppColors.cream
            : AppColors.textBrown;

    final mutedColor = dark
        ? AppColors.darkMuted
        : cocoa
            ? const Color(0xFFD2BCA8)
            : AppColors.mutedBrown;

    final borderColor = dark
        ? AppColors.darkBorder
        : cocoa
            ? AppColors.brown800
            : const Color(0xFFD8C5B4);

    final scheme = ColorScheme.fromSeed(
      seedColor: cocoa
          ? AppColors.gold
          : dark
              ? AppColors.gold
              : AppColors.violet,
      brightness: brightness,
      primary: cocoa
          ? AppColors.gold
          : dark
              ? AppColors.gold
              : AppColors.violet,
      secondary: AppColors.gold,
      surface: surface,
      onSurface: textColor,
      error: AppColors.red,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
    );

    return base.copyWith(
      scaffoldBackgroundColor: background,

      textTheme: GoogleFonts.dmSansTextTheme(base.textTheme).apply(
        bodyColor: textColor,
        displayColor: textColor,
      ),

      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: textColor,
        elevation: 0,
        centerTitle: false,
      ),

      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: borderColor),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: borderColor),
        ),
      ),

      dividerTheme: DividerThemeData(
        color: borderColor,
      ),

      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        textStyle: TextStyle(color: textColor),
      ),

      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        titleTextStyle: TextStyle(
          color: textColor,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: TextStyle(
          color: mutedColor,
        ),
      ),

      extensions: [
        AppPalette(
          dark: dark,
          cocoa: cocoa,
        ),
      ],
    );
  }

  // LIGHT MODE
  static ThemeData get light => _build(Brightness.light);

  // TRUE DARK MODE
  static ThemeData get dark => _build(Brightness.dark);

  // SYSTEM DEFAULT / COCOA
  static ThemeData get cocoa => _build(
        Brightness.dark,
        cocoa: true,
      );
}
