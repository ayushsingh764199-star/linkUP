import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../motion/motion.dart';

/// How strong the phone is.
enum Power { light, medium, strong }

/// What this phone can do and what state it's in right now. Android tells us through
/// android_src/MainActivity.kt; on other systems the safe middle values below are used.
class Device {
  static const _channel = MethodChannel('linkup/device');
  static int ramMb = 0; // 0 = unknown
  static int cores = 0;
  static bool lowRam = false;
  static bool saver = false; // battery saver is on
  static bool hot = false; // the phone is overheating
  static bool dataSaver = false;

  static Power get power {
    if (lowRam || (ramMb > 0 && ramMb < 3300) || (cores > 0 && cores < 6 && ramMb < 4300 && ramMb > 0)) return Power.light;
    return ramMb >= 5600 ? Power.strong : Power.medium; // phones report a little less than the box says
  }

  static bool get resting => saver || hot;

  static Future<void> init() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') update(call.arguments as Map);
      });
      try {
        update(await _channel.invokeMethod<Map>('info').timeout(const Duration(seconds: 1)) ?? {});
      } catch (_) {} // keep the middle values
    }
    _memory();
  }

  static void update(Map m) {
    ramMb = m['ramMb'] as int? ?? 0;
    cores = m['cores'] as int? ?? 0;
    lowRam = m['lowRam'] == true;
    saver = m['saver'] == true;
    hot = m['hot'] == true;
    dataSaver = m['dataSaver'] == true;
    _memory();
    Motion.refresh();
  }

  /// How much memory opened photos may keep, so small phones don't close the app.
  static void _memory() {
    PaintingBinding.instance.imageCache.maximumSizeBytes =
        switch (power) { Power.light => 40, Power.medium => 100, Power.strong => 200 } << 20;
  }

  /// How wide (in real pixels) a photo needs to be on this screen when [columns] sit side by side.
  /// Decoding a photo any bigger wastes memory and makes scrolling jump.
  static int photoWidth(BuildContext context, int columns) {
    final size = MediaQuery.sizeOf(context);
    final dpr = math.min(MediaQuery.devicePixelRatioOf(context), power == Power.light ? 2.0 : 3.5);
    // ×1.4: a wide photo filling a tall frame needs extra pixels.
    return (math.min(size.width, wide) / columns * dpr * 1.4 / 100).ceil() * 100;
  }

  /// One line for the settings page.
  static String get about => [
        if (ramMb > 0) '${(ramMb / 1024).ceil()} GB RAM',
        switch (power) { Power.light => 'light', Power.medium => 'balanced', Power.strong => 'full' },
      ].join(' · ');

  static String? get note => hot
      ? 'Your phone is hot, so effects are resting.'
      : saver
          ? 'Battery saver is on, so effects are resting.'
          : dataSaver
              ? "Data Saver is on, so videos don't play by themselves."
              : null;

  /// The widest our screens get. Tablets, open foldables and sideways phones centre them.
  static const wide = 680.0;
}

/// Keeps a screen at a comfortable width on tablets, foldables and sideways phones.
/// The widgets are the same at every size, so turning the phone never loses what you typed.
class Frame extends StatelessWidget {
  final Widget child;
  final Color color;
  const Frame({super.key, required this.child, required this.color});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final fits = mq.size.width <= Device.wide;
    return ColoredBox(
      color: color,
      child: Center(
        child: SizedBox(
          width: fits ? mq.size.width : Device.wide,
          child: MediaQuery(
            data: fits
                ? mq
                : mq.copyWith(
                    size: Size(Device.wide, mq.size.height),
                    padding: _middle(mq.padding, mq.size.width),
                    viewPadding: _middle(mq.viewPadding, mq.size.width),
                  ),
            child: child,
          ),
        ),
      ),
    );
  }

  /// Side notches only matter if they reach into the centred part.
  static EdgeInsets _middle(EdgeInsets p, double width) {
    final gap = (width - Device.wide) / 2;
    return p.copyWith(left: math.max(0, p.left - gap), right: math.max(0, p.right - gap));
  }
}
