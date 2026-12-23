import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/device.dart';
import '../core/lang.dart';
import '../core/theme.dart';
import '../motion/effects.dart';
import '../motion/motion.dart';
import '../motion/scenes.dart';
import 'auto_video.dart';

void toast(BuildContext context, Object message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(tr('$message'))));
}

/// A person's picture, or their first letter on a pastel circle.
class Avatar extends StatelessWidget {
  final Map<String, dynamic>? user;
  final double size;
  final bool ring;
  final double radius; // 0.5 = circle; smaller = rounded square
  const Avatar(this.user, {super.key, this.size = 42, this.ring = false, this.radius = .5});

  @override
  Widget build(BuildContext context) {
    final id = (user?['id'] as int?) ?? 0;
    final name = (user?['name'] as String?) ?? '?';
    final url = Api.media(user?['avatar'] as String?);
    final r = BorderRadius.circular(size * radius);
    Widget inner = url.isEmpty
        ? Container(
            color: C.avatarBg(id),
            alignment: Alignment.center,
            child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * .42, color: C.avatarFg(id))),
          )
        : Image.network(url, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Container(color: C.avatarBg(id)));
    inner = ClipRRect(borderRadius: r, child: SizedBox(width: size, height: size, child: inner));
    if (!ring) return inner;
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(size), border: Border.all(color: C.blue, width: 2)),
      child: inner,
    );
  }
}

/// Overlapping avatars: (M)(A)(R)(+3)
class AvatarStack extends StatelessWidget {
  final List<Map<String, dynamic>> users;
  final double size;
  final int max;
  const AvatarStack(this.users, {super.key, this.size = 30, this.max = 4});

  @override
  Widget build(BuildContext context) {
    final shown = users.take(max).toList();
    final extra = users.length - shown.length;
    final count = shown.length + (extra > 0 ? 1 : 0);
    return SizedBox(
      height: size,
      width: count == 0 ? 0 : size + (count - 1) * size * .7,
      child: Stack(children: [
        for (var i = 0; i < shown.length; i++)
          Positioned(
            left: i * size * .7,
            child: Container(
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.card, width: 2)),
              child: Avatar(shown[i], size: size - 4),
            ),
          ),
        if (extra > 0)
          Positioned(
            left: shown.length * size * .7,
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: C.night, shape: BoxShape.circle, border: Border.all(color: C.card, width: 2)),
              child: Text('+$extra', style: TextStyle(color: Colors.white, fontSize: size * .36, fontWeight: FontWeight.w800)),
            ),
          ),
      ]),
    );
  }
}

/// White (or dark) round icon button with a soft shadow — used in every top bar.
class RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String tooltip;
  final bool dark;
  final double size;
  final Widget? badge;
  const RoundButton(this.icon, {super.key, this.onTap, required this.tooltip, this.dark = false, this.size = 44, this.badge});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tr(tooltip),
      child: Pressable(
        onTap: onTap,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(color: dark ? C.night : C.card, borderRadius: BorderRadius.circular(14), border: dark ? null : Border.all(color: C.line)),
            child: Icon(icon, size: size * .45, color: dark ? Colors.white : C.ink),
          ),
          if (badge != null) Positioned(right: -4, top: -4, child: badge!),
        ]),
      ),
    );
  }
}

/// Small red/blue count badge that pops in.
class CountBadge extends StatelessWidget {
  final int count;
  final Color color;
  const CountBadge(this.count, {super.key, this.color = C.heart});

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return PopIn(
      key: ValueKey(count),
      child: Container(
        constraints: const BoxConstraints(minWidth: 20),
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.card, width: 2)),
        child: Text(count > 99 ? '99+' : '$count', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
      ),
    );
  }
}

/// Rounded white card with the soft blue shadow.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final Color? color;
  final double radius;
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin = EdgeInsets.zero,
      this.color, this.radius = 18});

  @override
  Widget build(BuildContext context) => Container(
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(color: color ?? C.card, borderRadius: BorderRadius.circular(radius), border: Border.all(color: C.line)),
        child: Material(type: MaterialType.transparency, child: child), // so tap ripples show on top of the card
      );
}

/// Pill-shaped chip (e.g. "Goa Gang", "closes in 3h").
class Chip2 extends StatelessWidget {
  final String text;
  final Color? bg;
  final Color? fg;
  final IconData? icon;
  const Chip2(this.text, {super.key, this.bg, this.fg, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: bg ?? C.cloud, borderRadius: BorderRadius.circular(9)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg ?? C.sub), const SizedBox(width: 5)],
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg ?? C.sub, fontSize: 12, fontWeight: FontWeight.w700))),
        ]),
      );
}

/// One of several choices ("Light", "Dark", "3 days"). The chosen one is filled.
class Choice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? avatar;
  const Choice(this.label, {super.key, required this.selected, required this.onTap, this.avatar});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Pressable(
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.s.d(180),
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.fromLTRB(avatar == null ? 16 : 8, 10, 16, 10),
            decoration: BoxDecoration(
              color: selected ? C.ink : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? C.ink : C.line, width: 1.5),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (avatar != null) ...[avatar!, const SizedBox(width: 8)],
              Text(label, style: TextStyle(fontWeight: FontWeight.w600, color: selected ? C.card : C.ink)),
            ]),
          ),
        ),
      );
}

/// Big pill button (dark or blue).
class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool dark;
  final IconData? icon;
  final bool busy;
  final Color? color;
  const PillButton(this.label, {super.key, this.onTap, this.dark = false, this.icon, this.busy = false, this.color});

  @override
  Widget build(BuildContext context) {
    final bg = color ?? (dark ? C.night : C.blue);
    return Pressable(
      onTap: busy ? null : onTap,
      child: AnimatedOpacity(
        duration: Motion.s.d(200),
        opacity: onTap == null ? .5 : 1.0,
        child: Container(
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          alignment: Alignment.center,
          child: AnimatedSwitcher(
            duration: Motion.s.d(200),
            child: busy
                ? const SizedBox(key: ValueKey('busy'), width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                // Long labels shrink a little instead of running over the edge.
                : FittedBox(
                    key: ValueKey(label),
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 8)],
                    Text(tr(label), style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                  ])),
          ),
        ),
      ),
    );
  }
}

/// Friendly empty state with a floating logo.
class EmptyState extends StatelessWidget {
  final String title;
  final String body;
  final Widget? action;
  final SceneKind? scene; // a small looping animation instead of the logo
  const EmptyState({super.key, required this.title, required this.body, this.action, this.scene});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (scene == null)
            const LinkUpLogo(size: 72)
          else
            Scene(scene!, width: 210, ink: C.ink, paper: C.dark ? C.night : Colors.white, accent: C.blue, pop: C.lime),
          const SizedBox(height: 18),
          Text(tr(title), textAlign: TextAlign.center, style: const TextStyle(fontFamily: 'Display', fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5)),
          const SizedBox(height: 6),
          Text(tr(body), textAlign: TextAlign.center, style: TextStyle(color: C.muted, height: 1.45)),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ]),
      );
}

/// The LinkUp logo: two rounded links that snap together with a bounce.
/// [animate] plays the snap once; [progress] can drive it (e.g. pull-to-refresh).
class LinkUpLogo extends StatefulWidget {
  final double size;
  final bool animate;
  final bool tile; // coloured rounded square behind it
  final bool light; // white links, for use on colour
  const LinkUpLogo({super.key, this.size = 96, this.animate = true, this.tile = true, this.light = false});

  @override
  State<LinkUpLogo> createState() => _LinkUpLogoState();
}

class _LinkUpLogoState extends State<LinkUpLogo> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Motion.s.d(1100));

  @override
  void initState() {
    super.initState();
    if (widget.animate && _c.duration != Duration.zero) {
      _c.forward();
    } else {
      _c.value = 1;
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
        builder: (_, __) => CustomPaint(
          size: Size.square(widget.size),
          painter: _LogoPainter(Motion.s.springy ? Curves.elasticOut.transform(_c.value) : Curves.easeOut.transform(_c.value), widget.tile, widget.light),
        ),
      );
}

class _LogoPainter extends CustomPainter {
  final double t;
  final bool tile, light;
  _LogoPainter(this.t, this.tile, this.light);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 132;
    canvas.scale(s);
    if (tile) {
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 132, 132), const Radius.circular(36)), Paint()..color = C.blue);
    }
    final gap = (1 - t) * 14; // links start apart, then lock together
    final ringA = Paint()
      ..color = tile || light ? Colors.white : C.blue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11;
    final ringB = Paint()
      ..color = tile || light ? C.lime : C.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11;
    canvas.save();
    canvas.translate(-gap, gap * .6);
    canvas.rotate((1 - t) * -0.14);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(22, 40, 58, 52), const Radius.circular(26)), ringA);
    canvas.restore();
    canvas.save();
    canvas.translate(gap, -gap * .6);
    canvas.rotate((1 - t) * 0.14);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(52, 40, 58, 52), const Radius.circular(26)), ringB);
    canvas.restore();
    canvas.drawCircle(const Offset(66, 66), 6 * t.clamp(0.0, 1.0), Paint()..color = tile || light ? Colors.white : C.blue);
  }

  @override
  bool shouldRepaint(_LogoPainter old) => old.t != t;
}

/// Network image (or a self-playing video) with a shimmer while loading and a soft fallback on error.
class NetImage extends StatelessWidget {
  final String? path;
  final BoxFit fit;
  final int columns; // how many sit side by side, so small tiles use less memory
  const NetImage(this.path, {super.key, this.fit = BoxFit.cover, this.columns = 1});

  @override
  Widget build(BuildContext context) {
    if (isVideo(path)) return AutoVideo(path!);
    final url = Api.media(path);
    if (url.isEmpty) return Container(color: C.cloud);
    return Image.network(
      url,
      fit: fit,
      // Full-screen photos (contain) keep their detail for zooming, except on phones short of memory.
      cacheWidth: kIsWeb || (fit == BoxFit.contain && Device.power != Power.light) ? null : Device.photoWidth(context, columns),
      frameBuilder: (_, child, frame, sync) => sync
          ? child
          : AnimatedOpacity(opacity: frame == null ? 0.0 : 1.0, duration: Motion.s.d(350), curve: Curves.easeOut, child: child),
      loadingBuilder: (_, child, progress) => progress == null
          ? child
          : const Stack(fit: StackFit.expand, children: [Shimmer(height: double.infinity, radius: 0)]),
      errorBuilder: (_, __, ___) => Container(
        color: C.cloud,
        alignment: Alignment.center,
        child: const Icon(Icons.image_not_supported_outlined, color: C.sky),
      ),
    );
  }
}

/// Section heading.
class Heading extends StatelessWidget {
  final String text;
  final Widget? trailing;
  final EdgeInsets padding;
  const Heading(this.text, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(22, 22, 16, 10)});

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(children: [
          Expanded(child: Text(tr(text), style: const TextStyle(fontFamily: 'Display', fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: -.4))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Confirms something with a friendly dialog. Returns true on "yes".
Future<bool> confirm(BuildContext context, String title, String body, {String yes = 'Yes', bool danger = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(tr(title), style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(tr(body)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: C.heart) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr(yes)),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Asks for one line of text in a dialog.
Future<String?> askText(BuildContext context, String title,
    {String hint = '', String initial = '', bool obscure = false, String ok = 'Save'}) async {
  final ctrl = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(tr(title), style: const TextStyle(fontWeight: FontWeight.w800)),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        obscureText: obscure,
        decoration: InputDecoration(hintText: tr(hint)),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: Text(tr(ok))),
      ],
    ),
  );
  return r;
}

/// Tiny helper so a list of pills can wrap.
double clampD(double v, double lo, double hi) => math.max(lo, math.min(hi, v));
