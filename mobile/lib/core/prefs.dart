import 'dart:ui' show Brightness, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Choices saved on this phone: dark mode, accent colour, language.
class Prefs {
  static String mode = 'system'; // system | light | dark
  static String accent = 'blue';
  static String lang = 'en'; // en | hi

  /// Goes up when any choice changes; the app listens and redraws everything.
  static final version = ValueNotifier<int>(0);

  static bool get isDark =>
      mode == 'dark' || (mode == 'system' && PlatformDispatcher.instance.platformBrightness == Brightness.dark);

  static Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    mode = p.getString('theme') ?? 'system';
    accent = p.getString('accent') ?? 'blue';
    lang = p.getString('lang') ?? 'en';
  }

  static Future<void> set({String? theme, String? color, String? language}) async {
    mode = theme ?? mode;
    accent = color ?? accent;
    lang = language ?? lang;
    version.value++;
    final p = await SharedPreferences.getInstance();
    await p.setString('theme', mode);
    await p.setString('accent', accent);
    await p.setString('lang', lang);
  }
}
