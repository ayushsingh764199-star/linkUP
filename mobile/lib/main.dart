import 'package:flutter/material.dart';

import 'core/session.dart';
import 'core/theme.dart';
import 'motion/motion.dart';
import 'screens/auth_screen.dart';
import 'screens/shell.dart';
import 'screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Motion.init(); // detect 30/60/90/120 Hz and pick the effect level
  runApp(const LinkUpApp());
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
