// Reusable animation building blocks. Every one of them reads Motion.s, so on a
// slow phone they automatically get shorter/simpler, and on 120 Hz they get the full show.
import 'dart:math' as math;

import 'package:animations/animations.dart';
import 'package:flutter/material.dart';

import '../core/device.dart';
import '../core/theme.dart';
import 'motion.dart';

/// Fades + slides a child into place, after an optional delay (for staggered lists).
class FadeSlideIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Offset from;
  final int ms;
  const FadeSlideIn({super.key, required this.child, this.delay = Duration.zero, this.from = const Offset(0, 28), this.ms = 600});

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.s.d(widget.ms));
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: const Cubic(.2, .8, .2, 1));

  @override
  void initState() {
    super.initState();
    if (_c.duration == Duration.zero) {
      _c.value = 1;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: _t.value.clamp(0.0, 1.0),
        child: Transform.translate(offset: widget.from * (1 - _t.value), child: child),
      ),
    );
  }
}

/// Pops a child in with a springy scale (badges, avatars, stories).
class PopIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  const PopIn({super.key, required this.child, this.delay = Duration.zero});

  @override
  State<PopIn> createState() => _PopInState();
}

class _PopInState extends State<PopIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.s.d(560));
  late final Animation<double> _scale =
      CurvedAnimation(parent: _c, curve: Motion.s.springy ? Curves.easeOutBack : Curves.easeOut);

  @override
  void initState() {
    super.initState();
    if (_c.duration == Duration.zero) {
      _c.value = 1;
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (_, child) => Opacity(
          opacity: _c.value.clamp(0.0, 1.0),
          child: Transform.scale(scale: .6 + .4 * _scale.value, child: child),
        ),
      );
}

/// Shrinks slightly while pressed, springs back on release, with a haptic tick.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;
  final double scale;
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.onDoubleTap, this.scale = .94});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null || widget.onDoubleTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: () => _set(false),
      onTap: widget.onTap == null
          ? null
          : () {
              Motion.tick();
              widget.onTap!();
            },
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              _set(false);
              Motion.thump();
              widget.onLongPress!();
            },
      onDoubleTap: widget.onDoubleTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Motion.s.d(_down ? 90 : 260),
        curve: _down ? Curves.easeOut : (Motion.s.springy ? Curves.elasticOut : Curves.easeOut),
        child: widget.child,
      ),
    );
  }
}

/// Animated number (money, counts) that rolls from the old value to the new one.
class CountUp extends StatelessWidget {
  final num value;
  final String Function(num v) format;
  final TextStyle? style;
  const CountUp({super.key, required this.value, required this.format, this.style});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: Motion.s.d(900),
      curve: Curves.easeOutCubic,
      builder: (_, v, __) => Text(format(v), style: style),
    );
  }
}

/// A progress bar that grows with a spring — used by poll options.
class SpringBar extends StatelessWidget {
  final double fraction;
  final Color color;
  final double height;
  const SpringBar({super.key, required this.fraction, required this.color, this.height = 10});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(color: C.cloud, borderRadius: BorderRadius.circular(height)),
      alignment: Alignment.centerLeft,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: fraction.clamp(0.0, 1.0)),
        duration: Motion.s.d(900),
        curve: Motion.s.springy ? Curves.elasticOut : Curves.easeOutCubic,
        builder: (_, f, __) => FractionallySizedBox(
          widthFactor: f.clamp(0.0, 1.0),
          child: AnimatedContainer(
            duration: Motion.s.d(300),
            height: height,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(height)),
          ),
        ),
      ),
    );
  }
}

/// Bursts of particles. Wrap anything, then call `key.currentState!.fire()`.
/// style: hearts (pink dots flying out) or confetti (colourful pieces falling).
enum BurstStyle { hearts, confetti }

class Burst extends StatefulWidget {
  final Widget child;
  final BurstStyle style;
  const Burst({super.key, required this.child, this.style = BurstStyle.confetti});

  @override
  State<Burst> createState() => BurstState();
}

class BurstState extends State<Burst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  List<_Particle> _parts = [];

  void fire() {
    final n = widget.style == BurstStyle.hearts ? (Motion.s.particles ~/ 2) : Motion.s.particles;
    if (n == 0 || !Motion.s.confetti) return;
    final r = math.Random();
    final colors = [C.blue, C.sky, C.spark, C.heart, Color(0xFF3ECF8E), Color(0xFFFFD23F)];
    _parts = List.generate(n, (i) {
      final angle = widget.style == BurstStyle.hearts ? (i / n) * math.pi * 2 : -math.pi / 2 + (r.nextDouble() - .5) * 2.2;
      final speed = widget.style == BurstStyle.hearts ? 60 + r.nextDouble() * 40 : 180 + r.nextDouble() * 160;
      return _Particle(angle, speed, widget.style == BurstStyle.hearts ? C.heart : colors[i % colors.length],
          3 + r.nextDouble() * 4, r.nextDouble() * math.pi);
    });
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, __) => _c.isAnimating
                  ? CustomPaint(painter: _BurstPainter(_parts, _c.value, widget.style))
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }
}

class _Particle {
  final double angle, speed, size, spin;
  final Color color;
  _Particle(this.angle, this.speed, this.color, this.size, this.spin);
}

class _BurstPainter extends CustomPainter {
  final List<_Particle> parts;
  final double t;
  final BurstStyle style;
  _BurstPainter(this.parts, this.t, this.style);

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final ease = Curves.easeOutCubic.transform(t);
    for (final p in parts) {
      final gravity = style == BurstStyle.confetti ? 260 * t * t : 0;
      final pos = center + Offset(math.cos(p.angle), math.sin(p.angle)) * p.speed * ease + Offset(0, gravity.toDouble());
      final paint = Paint()..color = p.color.withOpacity((1 - t).clamp(0.0, 1.0));
      if (style == BurstStyle.hearts) {
        canvas.drawCircle(pos, p.size * (1 - t * .5), paint);
      } else {
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(p.spin + t * 8);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: p.size * 2, height: p.size), const Radius.circular(1.5)), paint);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t;
}

/// The big heart that pops in the middle of a photo when you double-tap it.
class BigHeart extends StatefulWidget {
  const BigHeart({super.key});
  @override
  State<BigHeart> createState() => BigHeartState();
}

class BigHeartState extends State<BigHeart> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  void show() {
    if (Motion.s.reduced) return;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) {
          if (!_c.isAnimating) return const SizedBox.shrink();
          final t = _c.value;
          final scale = t < .35 ? Curves.easeOutBack.transform(t / .35) * 1.1 : 1.1 - (t - .35) * .3;
          final opacity = t < .7 ? 1.0 : (1 - (t - .7) / .3);
          return Opacity(
            opacity: opacity.clamp(0.0, 1.0),
            child: Transform.scale(
              scale: scale,
              child: const Icon(Icons.favorite_rounded, color: Colors.white, size: 110,
                  shadows: [Shadow(color: Color(0x55FF4D6D), blurRadius: 30)]),
            ),
          );
        },
      ),
    );
  }
}

/// Grey shimmering placeholder while content loads (skeleton screen).
class Shimmer extends StatefulWidget {
  final double height;
  final double? width;
  final double radius;
  const Shimmer({super.key, required this.height, this.width, this.radius = 24});

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void initState() {
    super.initState();
    if (!Motion.s.reduced) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        height: widget.height,
        width: widget.width,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment(-1 + _c.value * 3, 0),
            end: Alignment(_c.value * 3, 0),
            colors: const [Color(0xFFEFF4FB), Color(0xFFF8FBFF), Color(0xFFEFF4FB)],
          ),
        ),
      ),
    );
  }
}

/// Bouncing "typing…" dots.
class TypingDots extends StatefulWidget {
  const TypingDots({super.key});
  @override
  State<TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200));

  @override
  void initState() {
    super.initState();
    if (!Motion.s.reduced) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (i) {
          final phase = ((_c.value - i * .15) % 1.0);
          final y = phase < .3 ? -5 * math.sin(phase / .3 * math.pi) : 0.0;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5),
            child: Transform.translate(
              offset: Offset(0, y),
              child: Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFF9CB0CC), shape: BoxShape.circle)),
            ),
          );
        }),
      ),
    );
  }
}

/// Page transitions: screens slide + fade along a shared axis (Material motion).
Route<T> slideRoute<T>(Widget page, {SharedAxisTransitionType type = SharedAxisTransitionType.horizontal}) {
  return PageRouteBuilder<T>(
    transitionDuration: Motion.s.d(420),
    reverseTransitionDuration: Motion.s.d(340),
    pageBuilder: (_, __, ___) => Frame(color: C.bg, child: page),
    transitionsBuilder: (_, a, b, child) => Motion.s.tier == MotionTier.low
        ? FadeTransition(opacity: a, child: child)
        : SharedAxisTransition(animation: a, secondaryAnimation: b, transitionType: type, fillColor: Colors.transparent, child: child),
  );
}

/// Fade-through route used for full-screen photo viewers (so the Hero zoom shows).
Route<T> fadeRoute<T>(Widget page) => PageRouteBuilder<T>(
      opaque: false,
      transitionDuration: Motion.s.d(380),
      reverseTransitionDuration: Motion.s.d(300),
      pageBuilder: (_, __, ___) => page,
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    );

Future<T?> push<T>(BuildContext context, Widget page) => Navigator.of(context).push<T>(slideRoute<T>(page));
