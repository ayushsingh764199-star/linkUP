import 'package:flutter/material.dart';

import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../widgets/common.dart';

/// The end-of-plan recap reel: photos play like a story with a slow
/// zoom ("Ken Burns"), cross-fades, a progress bar, and a stats card at the end.
class RecapScreen extends StatefulWidget {
  final Map<String, dynamic> plan;
  final List<Map<String, dynamic>> items;
  const RecapScreen({super.key, required this.plan, required this.items});
  @override
  State<RecapScreen> createState() => _RecapScreenState();
}

class _RecapScreenState extends State<RecapScreen> with SingleTickerProviderStateMixin {
  late final List<Map<String, dynamic>> _photos = widget.items.where((m) => m['kind'] == 'photo').take(20).toList();
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  int _i = 0;

  int get _slides => _photos.length + 1; // + stats card

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
    _c.forward();
  }

  void _next() {
    if (_i >= _slides - 1) {
      Navigator.pop(context);
      return;
    }
    setState(() => _i++);
    _c.forward(from: 0);
  }

  void _prev() {
    setState(() => _i = (_i - 1).clamp(0, _slides - 1));
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final people = {for (final m in widget.items) (m['uploader'] as Map)['name']}.toList();
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTapUp: (d) => d.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? _prev() : _next(),
        onLongPressStart: (_) => _c.stop(),
        onLongPressEnd: (_) => _c.forward(),
        child: Stack(fit: StackFit.expand, children: [
          AnimatedSwitcher(
            duration: Motion.s.d(600),
            child: _i < _photos.length
                ? AnimatedBuilder(
                    key: ValueKey(_i),
                    animation: _c,
                    builder: (_, child) => Transform.scale(
                      scale: Motion.s.parallax ? 1.0 + _c.value * .12 : 1.0, // slow zoom
                      alignment: _i.isEven ? Alignment.topLeft : Alignment.bottomRight,
                      child: child,
                    ),
                    child: NetImage(_photos[_i]['url'] as String?),
                  )
                : Container(
                    key: const ValueKey('stats'),
                    color: C.blue,
                    padding: const EdgeInsets.all(32),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const LinkUpLogo(size: 70),
                      const SizedBox(height: 24),
                      FadeSlideIn(
                        child: Text('${widget.plan['title']}', style: const TextStyle(color: Colors.white, fontFamily: 'Display', fontSize: 38, fontWeight: FontWeight.w800, height: 1.1)),
                      ),
                      const SizedBox(height: 18),
                      FadeSlideIn(
                        delay: Motion.s.d(150),
                        child: Text('${widget.items.length} photos & videos', style: const TextStyle(color: Colors.white, fontFamily: 'Display', fontSize: 22, fontWeight: FontWeight.w700)),
                      ),
                      FadeSlideIn(
                        delay: Motion.s.d(300),
                        child: Text('captured by ${people.join(', ')}', style: const TextStyle(color: Color(0xFFD9ECFF), fontSize: 16)),
                      ),
                      const SizedBox(height: 30),
                      FadeSlideIn(
                        delay: Motion.s.d(450),
                        child: Text(tr('same time next year? 🔁'), style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  ),
          ),
          // Story-style progress bars at the top.
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
              child: Column(children: [
                Row(children: [
                  for (var i = 0; i < _slides; i++)
                    Expanded(
                      child: Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(color: Colors.white30, borderRadius: BorderRadius.circular(3)),
                        alignment: Alignment.centerLeft,
                        child: i < _i
                            ? Container(color: Colors.white)
                            : i == _i
                                ? AnimatedBuilder(
                                    animation: _c,
                                    builder: (_, __) => FractionallySizedBox(widthFactor: _c.value, child: Container(color: Colors.white)),
                                  )
                                : null,
                      ),
                    ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  const Spacer(),
                  RoundButton(Icons.close_rounded, tooltip: 'Close recap', onTap: () => Navigator.pop(context)),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
