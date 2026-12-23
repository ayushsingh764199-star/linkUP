import 'package:flutter/material.dart';

import 'prefs.dart';

/// LinkUp colours. Most change with dark mode and the chosen accent colour, so they
/// are getters: never store them in a `const`.
class C {
  static bool get dark => Prefs.isDark;
  static Color _p(int light, int night) => Color(dark ? night : light);

  // Fixed colours
  static const sky = Color(0xFFA9B8FF);
  static const spark = Color(0xFFFF6A3D); // money owed, live moments
  static const heart = Color(0xFFFF4D6D);
  static const lime = Color(0xFFD5F25C); // small highlights on dark or cobalt

  // Accent (cobalt unless the user picked another). Used sparingly: actions and "you".
  static Color get blue => accentOf(Prefs.accent);
  static Color accentOf(String name) {
    final a = accents[name] ?? accents['blue']!;
    return Color(dark ? a.$2 : a.$1);
  }

  static const accents = {
    'blue': (0xFF2446E8, 0xFF5B78FF),
    'violet': (0xFF7A3FE0, 0xFF9A6BFA),
    'sunset': (0xFFC9441A, 0xFFE8693A),
    'mint': (0xFF0B7A5E, 0xFF189A78),
    'rose': (0xFFC22B5C, 0xFFE35582),
  };

  // Surfaces: flat and neutral. Depth comes from thin lines, not glows.
  static Color get bg => _p(0xFFF6F6F7, 0xFF0D0E11);
  static Color get card => _p(0xFFFFFFFF, 0xFF17191E);
  static Color get tint => bg;
  static Color get field => _p(0xFFECEDF0, 0xFF20232A);
  static Color get cloud => _p(0xFFECEDF0, 0xFF24272F); // chips and quiet blocks
  static Color get wash => _p(0xFFE4E6EB, 0xFF1C1F26);
  static Color get line => _p(0xFFE3E4E8, 0xFF2A2D35);
  static Color get edge => _p(0xFFB9BDC7, 0xFF555A67); // checkbox outlines
  static Color get night => _p(0xFF111216, 0xFF2B2F39); // dark buttons, nav bar (white text on top)

  // Text
  static Color get ink => _p(0xFF111216, 0xFFF3F4F6);
  static Color get sub => _p(0xFF3E424B, 0xFFCBCED6);
  static Color get muted => _p(0xFF5E636F, 0xFFA0A5B1);

  // Meanings
  static Color get green => _p(0xFF12704B, 0xFF6FD6A8);
  static Color get greenBg => _p(0xFFDDF3E7, 0xFF143328);
  static Color get sparkInk => _p(0xFFA8431A, 0xFFFFB08C);
  static Color get sparkBg => _p(0xFFFFEDE5, 0xFF38221A);
  static Color get err => _p(0xFFB0265A, 0xFFFF9DB0);
  static Color get errBg => _p(0xFFFFE8EC, 0xFF3B1822);

  /// Page background as a decoration (one flat colour).
  static LinearGradient get topWash => LinearGradient(colors: [bg, bg]);

  /// A barely-there lift for things that sit on the page.
  static List<BoxShadow> soft([double o = .10]) =>
      [BoxShadow(color: Colors.black.withOpacity(dark ? .25 : .04), blurRadius: 10, offset: const Offset(0, 2))];

  /// For things that really float: the nav bar, banners, photos in a stack.
  static List<BoxShadow> deep([double o = .28]) =>
      [BoxShadow(color: Colors.black.withOpacity(dark ? .5 : .18), blurRadius: 22, offset: const Offset(0, 8))];

  /// Pastel avatar backgrounds, picked from the user id so each friend keeps a colour.
  static const _avatarBg = [Color(0xFFC9E2FF), Color(0xFFFFD7B8), Color(0xFFD9F5E8), Color(0xFFFFD6E2), Color(0xFFE6DDFF)];
  static const _avatarFg = [Color(0xFF1C6CDB), Color(0xFF8A4A1F), Color(0xFF1F7A55), Color(0xFFB0305A), Color(0xFF5B3FB0)];
  static Color avatarBg(int id) => _avatarBg[id % _avatarBg.length];
  static Color avatarFg(int id) => _avatarFg[id % _avatarFg.length];
}

ThemeData linkupTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'Body',
    fontFamilyFallback: const ['Display'], // has the ₹ sign
    brightness: C.dark ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.blue,
      brightness: C.dark ? Brightness.dark : Brightness.light,
      primary: C.blue,
      onPrimary: Colors.white,
      surface: C.card,
    ),
    scaffoldBackgroundColor: C.bg,
    splashFactory: InkSparkle.splashFactory, // the soft "sparkle" ripple on taps
  );
  return base.copyWith(
    textTheme: base.textTheme
        .copyWith(
          bodyLarge: base.textTheme.bodyLarge?.copyWith(letterSpacing: 0),
          bodyMedium: base.textTheme.bodyMedium?.copyWith(letterSpacing: 0),
          titleLarge: base.textTheme.titleLarge?.copyWith(fontFamily: 'Display', fontWeight: FontWeight.w800, letterSpacing: -.4),
        )
        .apply(bodyColor: C.ink, displayColor: C.ink),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: C.blue,
        textStyle: const TextStyle(fontFamily: 'Body', fontWeight: FontWeight.w700, fontSize: 14),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: C.card,
      selectedColor: C.night,
      checkmarkColor: Colors.white,
      side: BorderSide(color: C.line),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      labelStyle: WidgetStateTextStyle.resolveWith((s) => TextStyle(
          fontFamily: 'Body', fontWeight: FontWeight.w600, fontSize: 14, color: s.contains(WidgetState.selected) ? Colors.white : C.ink)),
    ),
    listTileTheme: ListTileThemeData(iconColor: C.ink, titleTextStyle: TextStyle(fontFamily: 'Body', fontSize: 15.5, fontWeight: FontWeight.w500, color: C.ink)),
    appBarTheme: AppBarTheme(backgroundColor: C.bg, foregroundColor: C.ink, surfaceTintColor: Colors.transparent),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: C.blue, width: 1.6)),
      hintStyle: TextStyle(color: C.muted),
      labelStyle: TextStyle(color: C.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.blue,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: 'Body', fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.night,
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: C.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    dividerTheme: DividerThemeData(color: C.line, space: 1),
  );
}
