import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// LinkUp colours (same as the brand board).
class C {
  static const blue = Color(0xFF1C6CDB); // Link Blue — buttons, accents
  static const sky = Color(0xFF9CC8FF);
  static const cloud = Color(0xFFEEF5FF); // soft backgrounds
  static const night = Color(0xFF0E1726); // text, dark buttons, nav bar
  static const spark = Color(0xFFFF8A3D); // money owed, live moments
  static const card = Colors.white;
  static const sub = Color(0xFF3D4C63);
  static const muted = Color(0xFF5B6B82);
  static const line = Color(0xFFE2ECF8);
  static const green = Color(0xFF1F7A55);
  static const greenBg = Color(0xFFD9F5E8);
  static const heart = Color(0xFFFF4D6D);
  static const sparkBg = Color(0xFFFFF0E4);

  /// The light-blue wash at the top of most screens.
  static const topWash = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFD9ECFF), Color(0xFFF4F9FF), Colors.white],
    stops: [0, .28, .5],
  );

  static List<BoxShadow> soft([double o = .10]) =>
      [BoxShadow(color: blue.withOpacity(o), blurRadius: 30, offset: const Offset(0, 10))];
  static List<BoxShadow> dark([double o = .28]) =>
      [BoxShadow(color: night.withOpacity(o), blurRadius: 24, offset: const Offset(0, 10))];

  /// Pastel avatar backgrounds, picked from the user id so each friend keeps a colour.
  static const _avatarBg = [Color(0xFFC9E2FF), Color(0xFFFFD7B8), Color(0xFFD9F5E8), Color(0xFFFFD6E2), Color(0xFFE6DDFF)];
  static const _avatarFg = [blue, Color(0xFF8A4A1F), green, Color(0xFFB0305A), Color(0xFF5B3FB0)];
  static Color avatarBg(int id) => _avatarBg[id % _avatarBg.length];
  static Color avatarFg(int id) => _avatarFg[id % _avatarFg.length];
}

ThemeData linkupTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: C.blue, primary: C.blue, surface: Colors.white),
    scaffoldBackgroundColor: Colors.white,
    splashFactory: InkSparkle.splashFactory, // the soft "sparkle" ripple on taps
  );
  return base.copyWith(
    textTheme: GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(bodyColor: C.night, displayColor: C.night),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFF2F7FD),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20), borderSide: const BorderSide(color: C.blue, width: 1.6)),
      hintStyle: const TextStyle(color: C.muted),
      labelStyle: const TextStyle(color: C.muted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.blue,
        minimumSize: const Size(48, 52),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.night,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(32))),
    ),
    dividerTheme: const DividerThemeData(color: C.line, space: 1),
  );
}
