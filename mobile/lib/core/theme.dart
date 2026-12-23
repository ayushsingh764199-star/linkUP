import 'package:flutter/material.dart';

import 'prefs.dart';

/// LinkUp colours. Most change with dark mode and the chosen accent colour, so they
/// are getters: never store them in a `const`.
class C {
  static bool get dark => Prefs.isDark;
  static Color _p(int light, int night) => Color(dark ? night : light);

  // Fixed colours
  static const sky = Color(0xFF9CC8FF);
  static const spark = Color(0xFFFF8A3D); // money owed, live moments
  static const heart = Color(0xFFFF4D6D);

  // Accent (Link Blue unless the user picked another)
  static Color get blue => accentOf(Prefs.accent);
  static Color accentOf(String name) {
    final a = accents[name] ?? accents['blue']!;
    return Color(dark ? a.$2 : a.$1);
  }

  static const accents = {
    'blue': (0xFF1C6CDB, 0xFF3B82EE),
    'violet': (0xFF6B46D9, 0xFF8A6BF0),
    'sunset': (0xFFC94A17, 0xFFE0662F),
    'mint': (0xFF0B7F61, 0xFF17997A),
    'rose': (0xFFC4305F, 0xFFE0527F),
  };

  // Surfaces
  static Color get bg => _p(0xFFFFFFFF, 0xFF0B111C); // page background
  static Color get card => _p(0xFFFFFFFF, 0xFF161F2F); // cards, sheets, bubbles
  static Color get tint => _p(0xFFF4F9FF, 0xFF111927); // slightly tinted blocks
  static Color get field => _p(0xFFF2F7FD, 0xFF1B2637); // text fields
  static Color get cloud => _p(0xFFEEF5FF, 0xFF1C2A40); // chips, soft blue blocks
  static Color get wash => _p(0xFFD9ECFF, 0xFF14243C); // top of the screen
  static Color get line => _p(0xFFE2ECF8, 0xFF263349);
  static Color get edge => _p(0xFFC9D8EC, 0xFF3A4A64); // checkbox outlines
  static Color get night => _p(0xFF0E1726, 0xFF26344C); // dark buttons, nav bar (white text on top)

  // Text
  static Color get ink => _p(0xFF0E1726, 0xFFE8EEF8);
  static Color get sub => _p(0xFF3D4C63, 0xFFC3CEDF);
  static Color get muted => _p(0xFF5B6B82, 0xFF9AA9BF);

  // Meanings
  static Color get green => _p(0xFF1F7A55, 0xFF6FD6A8);
  static Color get greenBg => _p(0xFFD9F5E8, 0xFF143328);
  static Color get sparkInk => _p(0xFFB8571A, 0xFFFFB27F);
  static Color get sparkBg => _p(0xFFFFF0E4, 0xFF3A2516);
  static Color get err => _p(0xFFB0305A, 0xFFFF9DB0);
  static Color get errBg => _p(0xFFFFE8EC, 0xFF3B1822);

  /// The soft wash at the top of most screens.
  static LinearGradient get topWash => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [wash, tint, bg],
        stops: const [0, .28, .5],
      );

  static List<BoxShadow> soft([double o = .10]) =>
      [BoxShadow(color: (dark ? Colors.black : blue).withOpacity(dark ? .3 : o), blurRadius: 30, offset: const Offset(0, 10))];
  static List<BoxShadow> deep([double o = .28]) =>
      [BoxShadow(color: Colors.black.withOpacity(o), blurRadius: 24, offset: const Offset(0, 10))];

  /// Pastel avatar backgrounds, picked from the user id so each friend keeps a colour.
  static const _avatarBg = [Color(0xFFC9E2FF), Color(0xFFFFD7B8), Color(0xFFD9F5E8), Color(0xFFFFD6E2), Color(0xFFE6DDFF)];
  static const _avatarFg = [Color(0xFF1C6CDB), Color(0xFF8A4A1F), Color(0xFF1F7A55), Color(0xFFB0305A), Color(0xFF5B3FB0)];
  static Color avatarBg(int id) => _avatarBg[id % _avatarBg.length];
  static Color avatarFg(int id) => _avatarFg[id % _avatarFg.length];
}

ThemeData linkupTheme() {
  final base = ThemeData(
    useMaterial3: true,
    fontFamily: 'PlusJakartaSans',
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
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink),
    appBarTheme: AppBarTheme(backgroundColor: C.bg, foregroundColor: C.ink, surfaceTintColor: Colors.transparent),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: C.field,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: C.blue, width: 1.6)),
      hintStyle: TextStyle(color: C.muted),
      labelStyle: TextStyle(color: C.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.blue,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    ),
    dividerTheme: DividerThemeData(color: C.line, space: 1),
  );
}
