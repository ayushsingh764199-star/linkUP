import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';

enum SceneKind { plan, split, dump, chat }

/// Small looping animations that show what LinkUp does. Drawn in code (no video files), so they
/// stay sharp, weigh nothing and follow the colours around them.
///   plan  – votes land on a poll and one option wins
///   split – a bill breaks into equal coins, one for each friend
///   dump  – photos drop into a messy pile
///   chat  – bubbles pop up, a heart floats off
class Scene extends StatefulWidget {
  final SceneKind kind;
  final double width;
  final Color ink, paper, accent, pop;
  const Scene(this.kind, {super.key, this.width = 260, required this.ink, required this.paper, required this.accent, required this.pop});
  @override
  State<Scene> createState() => _SceneState();
}

class _SceneState extends State<Scene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 5200));

  @override
  void initState() {
    super.initState();
    Motion.s.reduced ? _c.value = .8 : _c.repeat(); // reduced motion: a still picture of the result
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            width: widget.width,
            height: widget.width * .8,
            child: CustomPaint(painter: _ScenePainter(_c, widget)),
          ),
        ),
      );
}

const _friends = [Color(0xFFFFB38A), Color(0xFFA9E5C5), Color(0xFFFFB3C7), Color(0xFFC9B8FF)];

class _ScenePainter extends CustomPainter {
  final Animation<double> time;
  final Scene s;
  _ScenePainter(this.time, this.s) : super(repaint: time);

  /// Progress 0→1 of a step that runs from [a] to [b] of the loop.
  double _at(double a, double b, [Curve curve = Curves.easeOutCubic]) => curve.transform(((time.value - a) / (b - a)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 300); // everything below is drawn on a 300 × 240 sheet
    final out = _at(.93, 1, Curves.easeIn); // whole picture slips away before the loop restarts
    canvas.saveLayer(const Rect.fromLTWH(-200, -400, 700, 900), Paint()..color = Colors.black.withOpacity(1 - out));
    switch (s.kind) {
      case SceneKind.plan:
        _plan(canvas);
      case SceneKind.split:
        _split(canvas);
      case SceneKind.dump:
        _dump(canvas);
      case SceneKind.chat:
        _chat(canvas);
    }
    canvas.restore();
  }

  void _box(Canvas c, Rect r, double radius, Color color) =>
      c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)), Paint()..color = color);

  void _text(Canvas c, String t, Offset at, double size, Color color, {bool center = false}) {
    final p = TextPainter(
      text: TextSpan(text: t, style: TextStyle(fontFamily: 'Display', fontWeight: FontWeight.w800, fontSize: size, color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(c, center ? at - Offset(p.width / 2, p.height / 2) : at);
    p.dispose();
  }

  void _face(Canvas c, Offset at, double r, int i) {
    c.drawCircle(at, r, Paint()..color = _friends[i % _friends.length]);
    final p = Paint()..color = const Color(0xFF111216);
    c.drawCircle(at + Offset(-r * .32, -r * .1), r * .11, p);
    c.drawCircle(at + Offset(r * .32, -r * .1), r * .11, p);
    c.drawArc(Rect.fromCenter(center: at + Offset(0, r * .12), width: r * .8, height: r * .7), .3, math.pi - .6, false,
        p..style = PaintingStyle.stroke..strokeWidth = r * .13..strokeCap = StrokeCap.round);
  }

  void _plan(Canvas c) {
    const labels = ['Fri', 'Sat', 'Sun'];
    const votes = [(0, .10), (1, .20), (1, .30), (1, .40)]; // (option, when it lands)
    final win = _at(.56, .66, Curves.easeOutBack);
    for (var i = 0; i < 3; i++) {
      final enter = _at(i * .03, .10 + i * .03);
      final y = 18.0 + i * 72;
      final winner = i == 1;
      c.save();
      c.translate(150 + (1 - enter) * 60, y + 28);
      final grow = winner ? 1 + .06 * win : 1 - .04 * win;
      c.scale(grow);
      c.translate(-150, -28);
      final fade = winner ? 1.0 : 1 - .45 * win;
      _box(c, const Rect.fromLTWH(10, 0, 280, 56), 16, s.paper.withOpacity(fade * enter));
      var filled = 0.0;
      for (final v in votes) {
        if (v.$1 == i) filled += _at(v.$2 + .05, v.$2 + .12);
      }
      final w = 280 * filled / 4;
      if (w > 1) {
        c.save();
        c.clipRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(10, 0, 280, 56), const Radius.circular(16)));
        c.drawRect(Rect.fromLTWH(10, 0, w, 56), Paint()..color = (winner ? s.pop : s.accent).withOpacity(winner ? 1 : .35 * fade));
        c.restore();
      }
      _text(c, labels[i], const Offset(28, 12), 24, s.ink.withOpacity(fade * enter));
      if (winner && win > 0) _tick(c, const Offset(262, 28), 13 * win);
      c.restore();
    }
    // Friends fly in and drop their vote.
    var seat = [0, 0, 0];
    for (final (n, v) in votes.indexed) {
      final p = _at(v.$2, v.$2 + .09, Curves.easeInOutCubic);
      if (p == 0) continue;
      final target = Offset(118.0 + seat[v.$1] * 30, 46.0 + v.$1 * 72);
      seat[v.$1]++;
      final from = Offset(60.0 + n * 60, 270);
      final at = Offset.lerp(from, target, p)! + Offset(0, -math.sin(p * math.pi) * 34);
      _face(c, at, 15, n);
    }
  }

  void _tick(Canvas c, Offset at, double r) {
    c.drawCircle(at, r, Paint()..color = const Color(0xFF111216));
    final path = Path()
      ..moveTo(at.dx - r * .42, at.dy + r * .02)
      ..lineTo(at.dx - r * .1, at.dy + r * .34)
      ..lineTo(at.dx + r * .45, at.dy - r * .3);
    c.drawPath(path, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = r * .2..strokeCap = StrokeCap.round);
  }

  void _split(Canvas c) {
    final enter = _at(0, .14, Curves.easeOutBack), shake = _at(.24, .32), burst = _at(.32, .46, Curves.easeInOutCubic);
    for (var i = 0; i < 4; i++) {
      final up = _at(.05 + i * .03, .16 + i * .03, Curves.easeOutBack);
      final happy = math.sin(_at(.46 + i * .03, .60 + i * .03, Curves.linear) * math.pi);
      _face(c, Offset(48.0 + i * 68, 262 - 56 * up - happy * 10), 24, i);
    }
    if (burst < 1) {
      final wobble = math.sin(shake * math.pi * 6) * 5 * (shake < 1 ? 1 : 0);
      c.save();
      c.translate(150 + wobble, -90 + 160 * enter);
      c.scale(1 - burst * .75);
      final h = Paint()..color = s.paper.withOpacity(1 - burst);
      final path = Path()..moveTo(-62, -62)..lineTo(62, -62)..lineTo(62, 56);
      for (var i = 0; i < 6; i++) {
        path
          ..lineTo(62 - (i * 2 + 1) * 10.33, 68)
          ..lineTo(62 - (i * 2 + 2) * 10.33, 56);
      }
      c.drawPath(path..close(), h);
      for (final (i, w) in const [60.0, 84.0, 46.0].indexed) {
        _box(c, Rect.fromLTWH(-44, -44.0 + i * 16, w, 6), 3, s.ink.withOpacity(.2 * (1 - burst)));
      }
      _text(c, '₹2,400', const Offset(0, 24), 27, s.ink.withOpacity(1 - burst), center: true);
      c.restore();
    }
    if (burst > 0) {
      for (var i = 0; i < 4; i++) {
        final p = _at(.32 + i * .02, .50 + i * .03, Curves.easeInOutCubic);
        final at = Offset.lerp(const Offset(150, 70), Offset(48.0 + i * 68, 142), p)! + Offset(0, -math.sin(p * math.pi) * 40);
        c.drawCircle(at, 29 * math.min(1, burst * 1.4), Paint()..color = s.pop);
        if (burst > .5) _text(c, '₹600', at, 16, const Color(0xFF111216), center: true);
      }
    }
  }

  void _dump(Canvas c) {
    const looks = [
      (Offset(104, 112), -.20, Color(0xFFFF8E72), Color(0xFF7A3FE0)),
      (Offset(196, 104), .16, Color(0xFF6FC7F2), Color(0xFFF7E3A1)),
      (Offset(122, 146), .10, Color(0xFF1F6F5C), Color(0xFFD5F25C)),
      (Offset(182, 140), -.09, Color(0xFFFFC2D9), Color(0xFF2446E8)),
      (Offset(150, 118), .03, Color(0xFFFF6A3D), Color(0xFFFFD23F)),
    ];
    for (final (i, (at, tilt, top, bottom)) in looks.indexed) {
      final p = _at(i * .10, i * .10 + .15, Curves.easeOutBack);
      if (p == 0) continue;
      final breathe = math.sin(time.value * math.pi * 2 + i) * 1.6;
      c.save();
      c.translate(at.dx, at.dy - (1 - p) * 230 + breathe);
      c.rotate(tilt + (1 - p) * (i.isEven ? 1.1 : -1.1));
      _box(c, const Rect.fromLTWH(-50, -60, 104, 128), 10, Colors.black.withOpacity(.14)); // soft edge below
      _box(c, const Rect.fromLTWH(-52, -64, 104, 128), 10, s.paper);
      const r = Rect.fromLTWH(-45, -57, 90, 96);
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(r, const Radius.circular(6)));
      c.drawRect(r, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]).createShader(r));
      c.drawCircle(const Offset(14, -20), 15, Paint()..color = Colors.white.withOpacity(.85));
      c.drawPath(Path()..moveTo(-60, 45)..lineTo(-16, -6)..lineTo(14, 26)..lineTo(30, 10)..lineTo(64, 45)..close(), Paint()..color = Colors.black.withOpacity(.28));
      c.restore();
      if (i == 4) {
        // The top one is a video: a play button that pulses.
        final pulse = 1 + .08 * math.sin(time.value * math.pi * 8);
        c.drawCircle(const Offset(0, -9), 18 * pulse, Paint()..color = const Color(0xFF111216));
        c.drawPath(Path()..moveTo(-5, -17)..lineTo(9, -9)..lineTo(-5, -1)..close(), Paint()..color = Colors.white);
      }
      c.restore();
    }
  }

  void _chat(Canvas c) {
    const rows = [(false, 150.0, .04), (true, 118.0, .22), (false, 176.0, .42)];
    for (final (i, (mine, w, t0)) in rows.indexed) {
      final p = _at(t0, t0 + .10, Curves.easeOutBack);
      if (p == 0) continue;
      final y = 24.0 + i * 70;
      final x = mine ? 292 - w : 48.0;
      c.save();
      final corner = Offset(mine ? 292 : 48, y + 50);
      c.translate(corner.dx, corner.dy);
      c.scale(p);
      c.translate(-corner.dx, -corner.dy);
      _box(c, Rect.fromLTWH(x, y, w, 50), 17, mine ? s.accent : s.paper);
      final words = (mine ? Colors.white : s.ink).withOpacity(mine ? .85 : .25);
      _box(c, Rect.fromLTWH(x + 16, y + 15, w - 46, 7), 3.5, words);
      _box(c, Rect.fromLTWH(x + 16, y + 29, (w - 32) * .5, 7), 3.5, words);
      c.restore();
      if (!mine) _face(c, Offset(24, y + 34), 16 * math.min(1, p), i);
    }
    for (var i = 0; i < 3; i++) {
      final p = _at(.60 + i * .05, .86 + i * .03, Curves.easeOut);
      if (p == 0 || p == 1) continue;
      _heart(c, Offset(206 + math.sin(p * 7 + i * 2) * 13 + i * 14, 176 - p * 150), 11.0 + i * 3, 1 - p);
    }
  }

  void _heart(Canvas c, Offset at, double r, double opacity) {
    final p = Path()
      ..moveTo(at.dx, at.dy + r)
      ..cubicTo(at.dx - r * 2, at.dy - r * .2, at.dx - r * .9, at.dy - r * 1.4, at.dx, at.dy - r * .45)
      ..cubicTo(at.dx + r * .9, at.dy - r * 1.4, at.dx + r * 2, at.dy - r * .2, at.dx, at.dy + r);
    c.drawPath(p, Paint()..color = const Color(0xFFFF4D6D).withOpacity(opacity));
  }

  @override
  bool shouldRepaint(_ScenePainter old) => old.s != s;
}
