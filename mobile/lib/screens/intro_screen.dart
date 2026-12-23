import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../motion/scenes.dart';

/// What LinkUp does, in three moving pictures. Shown once before the first login,
/// and again from Settings → How LinkUp works.
class IntroScreen extends StatefulWidget {
  final VoidCallback onDone;
  const IntroScreen({super.key, required this.onDone});
  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _IntroScreenState extends State<IntroScreen> {
  final _pages = PageController();
  int _page = 0;

  static const _black = Color(0xFF111216);
  static const _steps = [
    (SceneKind.plan, 'Plan it.', 'Vote on the day. No more 200 messages to pick a Saturday.', Color(0xFF2446E8), Colors.white, C.lime),
    (SceneKind.split, 'Split it.', 'Add the bill once. Everyone sees their share and pays by UPI.', C.lime, _black, C.spark),
    (SceneKind.dump, 'Dump it.', "Everyone's photos and videos from the day, in one place.", C.spark, _black, C.lime),
  ];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() => _page == _steps.length - 1
      ? widget.onDone()
      : _pages.nextPage(duration: Motion.s.d(420), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final (_, _, _, back, ink, _) = _steps[_page];
    return Scaffold(
      body: AnimatedContainer(
        duration: Motion.s.d(420),
        color: back,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 12, 0),
                  child: Row(children: [
                    Expanded(child: Text('linkup', style: TextStyle(fontFamily: 'Display', fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.6, color: ink))),
                    TextButton(onPressed: widget.onDone, child: Text(tr('Skip'), style: TextStyle(color: ink))),
                  ]),
                ),
                Expanded(
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: _steps.length,
                    onPageChanged: (i) => setState(() => _page = i),
                    itemBuilder: (_, i) {
                      final (kind, title, body, _, ink, pop) = _steps[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Expanded(
                            child: LayoutBuilder(
                              builder: (_, box) => Center(
                                child: Scene(kind,
                                    width: clampWidth(box), ink: _black, paper: Colors.white, accent: const Color(0xFF2446E8), pop: pop),
                              ),
                            ),
                          ),
                          Text(tr(title), style: TextStyle(fontFamily: 'Display', fontSize: 58, height: 1, fontWeight: FontWeight.w800, letterSpacing: -2.2, color: ink)),
                          const SizedBox(height: 10),
                          SizedBox(height: 78, child: Text(tr(body), style: TextStyle(fontSize: 18, height: 1.35, fontWeight: FontWeight.w500, color: ink))),
                        ]),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                  child: Row(children: [
                    for (var i = 0; i < _steps.length; i++)
                      AnimatedContainer(
                        duration: Motion.s.d(250),
                        width: i == _page ? 26 : 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(color: ink.withOpacity(i == _page ? 1 : .3), borderRadius: BorderRadius.circular(4)),
                      ),
                    const Spacer(),
                    Pressable(
                      onTap: _next,
                      child: AnimatedContainer(
                        duration: Motion.s.d(420),
                        height: 54,
                        padding: const EdgeInsets.symmetric(horizontal: 26),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(14)),
                        child: Text(tr(_page == _steps.length - 1 ? "Let's go" : 'Next'),
                            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: ink == _black ? Colors.white : _black)),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// As wide as fits, keeping the 5:4 shape inside the space above the text.
  static double clampWidth(BoxConstraints b) => (b.maxHeight / .8).clamp(120.0, b.maxWidth < 340 ? b.maxWidth : 340.0).toDouble();
}
