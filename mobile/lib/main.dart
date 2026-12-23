import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/api.dart';
import 'core/prefs.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'motion/motion.dart';
import 'screens/auth_screen.dart';
import 'screens/shell.dart';
import 'screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _reportCrashes();
  await Prefs.init(); // dark mode, colour, language
  await Motion.init(); // detect 30/60/90/120 Hz and pick the effect level
  runApp(const LinkUpApp());
}

/// Sends crashes in released apps to the server, so they show up on the admin page.
void _reportCrashes() {
  if (!kReleaseMode) return;
  final seen = <String>{};
  void send(Object error, StackTrace? stack) {
    final message = '$error'.split('\n').first;
    if (error is ApiException || error is NetworkImageLoadException || !seen.add(message) || seen.length > 10) return;
    Api.post('/client-errors', {
      'message': message.length > 500 ? message.substring(0, 500) : message,
      'stack': '$stack'.length > 4000 ? '$stack'.substring(0, 4000) : '$stack',
      'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
    }).catchError((_) => null);
  }

  final old = FlutterError.onError;
  FlutterError.onError = (d) {
    old?.call(d);
    if (!d.silent) send(d.exception, d.stack);
  };
  PlatformDispatcher.instance.onError = (e, s) {
    send(e, s);
    return true;
  };
}

class LinkUpApp extends StatefulWidget {
  const LinkUpApp({super.key});
  @override
  State<LinkUpApp> createState() => _LinkUpAppState();
}

class _LinkUpAppState extends State<LinkUpApp> with WidgetsBindingObserver {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Prefs.version.addListener(_redraw);
    Session.onLoggedOut = () => Session.navigatorKey.currentState?.popUntil((r) => r.isFirst);
    // Show the splash at least ~1.2 s so the logo animation finishes.
    Future.wait([Session.restore(), Future.delayed(const Duration(milliseconds: 1200))]).then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Prefs.version.removeListener(_redraw);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (Prefs.mode == 'system') _redraw();
  }

  /// Colours and language aren't inherited widgets, so tell every widget to draw again.
  void _redraw() {
    if (!mounted) return;
    setState(() {});
    void again(Element e) {
      e.markNeedsBuild();
      e.visitChildren(again);
    }

    (context as Element).visitChildren(again);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LinkUp',
      debugShowCheckedModeBanner: false,
      theme: linkupTheme(),
      navigatorKey: Session.navigatorKey,
      home: ValueListenableBuilder(
        valueListenable: Session.me,
        builder: (_, me, __) => AnimatedSwitcher(
          duration: Motion.s.d(500),
          switchInCurve: Curves.easeOutCubic,
          child: !_ready
              ? const SplashScreen(key: ValueKey('splash'))
              : me == null
                  ? const AuthScreen(key: ValueKey('auth'))
                  : const Shell(key: ValueKey('shell')),
        ),
      ),
    );
  }
}
