import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How fancy the animations are allowed to be on this phone.
///
/// - ultra  (120 Hz screens): every effect, extra-long springs, parallax, blur, confetti
/// - high   (90 Hz)        : every effect
/// - normal (60 Hz)        : every effect, slightly fewer particles
/// - low    (struggling / 30 fps / "reduce effects" on): no blur, no confetti,
///                           no parallax, short simple fades — so it never stutters
enum MotionTier { low, normal, high, ultra }

class MotionSpec {
  final MotionTier tier;
  final double fps;
  final bool reduced; // the phone's own "remove animations" accessibility setting
  const MotionSpec(this.tier, this.fps, {this.reduced = false});

  bool get blur => tier.index >= MotionTier.high.index && !reduced;
  bool get confetti => tier != MotionTier.low && !reduced;
  bool get parallax => tier != MotionTier.low && !reduced;
  bool get springy => tier != MotionTier.low && !reduced;
  int get particles => switch (tier) { MotionTier.ultra => 28, MotionTier.high => 22, MotionTier.normal => 16, _ => 0 };

  /// Scales a "normal" duration for this tier. Reduced motion → instant.
  Duration d(int ms) {
    if (reduced) return Duration.zero;
    if (tier == MotionTier.low) return Duration(milliseconds: (ms * .6).round());
    return Duration(milliseconds: ms);
  }

  /// Delay for the i-th item in a list (staggered entrance). Capped so long lists don't wait.
  Duration stagger(int i, [int stepMs = 55]) {
    if (reduced || tier == MotionTier.low) return Duration(milliseconds: (i.clamp(0, 4)) * 25);
    return Duration(milliseconds: i.clamp(0, 8) * stepMs);
  }

  String get label => '${fps.round()} fps · ${tier.name}${reduced ? ' · reduced' : ''}';
}

class Motion {
  static final spec = ValueNotifier<MotionSpec>(const MotionSpec(MotionTier.normal, 60));
  static MotionSpec get s => spec.value;
  static bool _userReduced = false;
  static bool _osReduced = false;
  static double _screenHz = 60;
  static int _janky = 0, _frames = 0;
  static bool _downgraded = false;

  /// Call once at startup.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _userReduced = prefs.getBool('reduce_effects') ?? false;

    // 1. Ask Android for its fastest screen mode (many phones default to 60 Hz for apps).
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await FlutterDisplayMode.setHighRefreshRate();
      } catch (_) {}
    }
    // 2. Read the screen's refresh rate.
    try {
      final displays = PlatformDispatcher.instance.displays;
      if (displays.isNotEmpty && displays.first.refreshRate > 0) _screenHz = displays.first.refreshRate;
    } catch (_) {}
    _osReduced = PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
    _apply();

    // 3. Watch real frame times. If the phone keeps missing frames, quietly drop to "low".
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void _onTimings(List<FrameTiming> timings) {
    if (_downgraded) return;
    final budgetUs = 1e6 / _screenHz;
    for (final t in timings) {
      _frames++;
      if (t.totalSpan.inMicroseconds > budgetUs * 1.6) _janky++;
    }
    if (_frames >= 240) {
      if (_janky / _frames > .25) {
        _downgraded = true; // more than 1 in 4 frames late → simplify effects
        _apply();
      }
      _frames = 0;
      _janky = 0;
    }
  }

  static void _apply() {
    MotionTier tier;
    if (_userReduced || _downgraded || _screenHz < 50) {
      tier = MotionTier.low;
    } else if (_screenHz >= 110) {
      tier = MotionTier.ultra;
    } else if (_screenHz >= 85) {
      tier = MotionTier.high;
    } else {
      tier = MotionTier.normal;
    }
    spec.value = MotionSpec(tier, _screenHz, reduced: _osReduced);
  }

  static bool get userReduced => _userReduced;

  static Future<void> setUserReduced(bool v) async {
    _userReduced = v;
    _downgraded = false;
    (await SharedPreferences.getInstance()).setBool('reduce_effects', v);
    _apply();
  }

  /// A light tap you can feel. Skipped on web/desktop.
  static void tick() {
    if (!kIsWeb) HapticFeedback.selectionClick();
  }

  static void thump() {
    if (!kIsWeb) HapticFeedback.mediumImpact();
  }
}
