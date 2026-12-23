import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'motion.dart';

/// Slow drifting colour clouds behind a screen. Drawn with soft gradients (no blur), so it's
/// cheap; on slow phones or with "reduce effects" it stands still.
class Aurora extends StatefulWidget {
  final Widget child;
  final List<Color>? colors;
  const Aurora({super.key, required this.child, this.colors});
  @override
  State<Aurora> createState() => _AuroraState();
}

class _AuroraState extends State<Aurora> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 18));

  @override
  void initState() {
    super.initState();
    if (Motion.s.parallax) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: _AuroraPainter(_c, C.bg, widget.colors ?? [C.blue, const Color(0xFF8A6BF0), C.spark], C.dark ? .34 : .22),
          ),
        ),
        widget.child,
      ]);
}

class _AuroraPainter extends CustomPainter {
  final Animation<double> t;
  final Color base;
  final List<Color> colors;
  final double strength;
  _AuroraPainter(this.t, this.base, this.colors, this.strength) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    final r = size.longestSide * .55;
    for (var i = 0; i < colors.length; i++) {
      final a = t.value * math.pi * 2 + i * math.pi * 2 / colors.length;
      final c = Offset(size.width * (.5 + .45 * math.cos(a)), size.height * (.3 + .28 * math.sin(a + i)));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [colors[i].withOpacity(strength), colors[i].withOpacity(0)])
              .createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter old) => old.base != base || old.strength != strength || old.colors.first != colors.first;
}

/// Frosted glass: blurs what's behind it on fast phones, a solid colour everywhere else.
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final Color color;
  const Glass({super.key, required this.child, this.radius = 99, required this.color});

  @override
  Widget build(BuildContext context) {
    final blur = Motion.s.blur;
    final box = DecoratedBox(
      decoration: BoxDecoration(
        color: blur ? color.withOpacity(.74) : color,
        borderRadius: BorderRadius.circular(radius),
        border: blur ? Border.all(color: Colors.white.withOpacity(.14)) : null,
      ),
      child: child,
    );
    if (!blur) return box;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14), child: box),
    );
  }
}

/// The glowing ring around new stories: a rainbow that turns slowly.
class StoryRing extends StatefulWidget {
  final Widget child;
  final double radius;
  const StoryRing({super.key, required this.child, this.radius = 24});
  @override
  State<StoryRing> createState() => _StoryRingState();
}

class _StoryRingState extends State<StoryRing> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 5));

  @override
  void initState() {
    super.initState();
    if (Motion.s.parallax) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(
          painter: _RingPainter(_c, widget.radius, C.blue),
          child: Padding(padding: const EdgeInsets.all(3), child: widget.child),
        ),
      );
}

class _RingPainter extends CustomPainter {
  final Animation<double> t;
  final double radius;
  final Color accent;
  _RingPainter(this.t, this.radius, this.accent) : super(repaint: t);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(1.5), Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = SweepGradient(
          colors: [accent, const Color(0xFF8A6BF0), C.heart, C.spark, accent],
          transform: GradientRotation(t.value * math.pi * 2),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.accent != accent || old.radius != radius;
}

/// Emojis that float up over the screen, like reactions in a live video.
/// Put it in a Stack and call `key.currentState?.fire('😂')`.
class EmojiRain extends StatefulWidget {
  const EmojiRain({super.key});
  @override
  State<EmojiRain> createState() => EmojiRainState();
}

class EmojiRainState extends State<EmojiRain> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  List<(TextPainter, double, double, double)> _drops = []; // picture, x (0–1), start delay, sway

  void fire(String emoji) {
    if (!Motion.s.confetti || emoji.isEmpty) return;
    _forget();
    final r = math.Random();
    _drops = List.generate(Motion.s.particles ~/ 2, (_) {
      final p = TextPainter(
        text: TextSpan(text: emoji, style: TextStyle(fontSize: 22 + r.nextDouble() * 22)),
        textDirection: TextDirection.ltr,
      )..layout();
      return (p, .08 + r.nextDouble() * .84, r.nextDouble() * .4, 10 + r.nextDouble() * 24);
    });
    _c.forward(from: 0);
  }

  void _forget() {
    for (final d in _drops) {
      d.$1.dispose();
    }
    _drops = [];
  }

  @override
  void dispose() {
    _c.dispose();
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, __) => _c.isAnimating
                ? CustomPaint(size: Size.infinite, painter: _RainPainter(_drops, _c.value))
                : const SizedBox.expand(),
          ),
        ),
      );
}

class _RainPainter extends CustomPainter {
  final List<(TextPainter, double, double, double)> drops;
  final double t;
  _RainPainter(this.drops, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    for (final (picture, x, delay, sway) in drops) {
      final p = ((t - delay) / (1 - .4)).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      final y = size.height * (1 - Curves.easeOut.transform(p) * .85);
      final dx = size.width * x + math.sin(p * math.pi * 3 + x * 9) * sway;
      final grow = p < .15 ? p / .15 : (p > .75 ? (1 - p) / .25 : 1.0); // pops in, shrinks away
      canvas.save();
      canvas.translate(dx, y);
      canvas.scale(grow);
      picture.paint(canvas, Offset(-picture.width / 2, -picture.height / 2));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RainPainter old) => old.t != t;
}

/// "😂🔥" and nothing else (up to 3 emojis)? Returns the first one, otherwise null.
String? onlyEmoji(String text) {
  final t = text.trim();
  if (t.isEmpty || t.characters.length > 3) return null;
  final emoji = RegExp(r'^[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}\u{1F3FB}-\u{1F3FF}\u{2190}-\u{21FF}]+$', unicode: true);
  return emoji.hasMatch(t) ? t.characters.first : null;
}
