import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/extras.dart';
import '../widgets/common.dart';

/// The two links snap together, the name rises in, then the app opens.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LinkField(
        color: C.blue,
        line: Colors.white.withOpacity(.10),
        child: const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            LinkUpLogo(size: 120, tile: false, light: true),
            SizedBox(height: 14),
            FadeSlideIn(
              delay: Duration(milliseconds: 350),
              child: Text('linkup', style: TextStyle(fontFamily: 'Display', color: Colors.white, fontSize: 46, fontWeight: FontWeight.w800, letterSpacing: -1.6)),
            ),
          ]),
        ),
      ),
    );
  }
}
