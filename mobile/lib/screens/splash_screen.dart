import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../motion/effects.dart';
import '../widgets/common.dart';

/// The two links snap together, the name rises in, then the app opens.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFD9ECFF), Colors.white]),
        ),
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const LinkUpLogo(size: 120),
            const SizedBox(height: 20),
            FadeSlideIn(
              delay: const Duration(milliseconds: 350),
              child: Text.rich(
                const TextSpan(children: [
                  TextSpan(text: 'link'),
                  TextSpan(text: 'up', style: TextStyle(color: C.blue)),
                ]),
                style: Theme.of(context).textTheme.displaySmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -1.5),
              ),
            ),
            const FadeSlideIn(
              delay: Duration(milliseconds: 550),
              child: Text('plan it. split it. dump it.', style: TextStyle(color: C.sub, fontWeight: FontWeight.w600)),
            ),
          ]),
        ),
      ),
    );
  }
}
