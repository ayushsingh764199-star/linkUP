import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'core/api.dart';
import 'core/device.dart';
import 'core/prefs.dart';
import 'core/redraw.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'motion/motion.dart';
import 'screens/auth_screen.dart';
import 'screens/intro_screen.dart';
import 'screens/shell.dart';
import 'screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _reportCrashes();
  await Prefs.init(); // dark mode, colour, language
  await Device.init(); // memory, battery saver, heat, Data Saver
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

class _LinkUpAppState extends State<LinkUpApp> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    Session.onLoggedOut = () => Session.navigatorKey.currentState?.popUntil((r) => r.isFirst);
    // Show the splash at least ~1.2 s so the logo animation finishes.
    Future.wait([Session.restore(), Future.delayed(const Duration(milliseconds: 1200))]).then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Redraw(
      builder: (_) => MaterialApp(
      title: 'LinkUp',
      debugShowCheckedModeBanner: false,
      theme: linkupTheme(),
      // Follow the phone's text size, up to 1.4×: past that, rows of buttons stop fitting small screens.
      builder: (_, child) => MediaQuery.withClampedTextScaling(minScaleFactor: .85, maxScaleFactor: 1.4, child: child!),
      navigatorKey: Session.navigatorKey,
      home: ValueListenableBuilder(
        valueListenable: Session.me,
        builder: (_, me, __) => AnimatedSwitcher(
          duration: Motion.s.d(500),
          switchInCurve: Curves.easeOutCubic,
          child: !_ready
              ? const SplashScreen(key: ValueKey('splash'))
              : me == null
                  ? !Prefs.introSeen
                      ? IntroScreen(key: const ValueKey('intro'), onDone: () {
                            Prefs.introDone();
                            setState(() {});
                          })
                      : const AuthScreen(key: ValueKey('auth'))
                  : Frame(key: const ValueKey('shell'), color: C.bg, child: const Shell()),
        ),
      ),
      ),
    );
  }
}
