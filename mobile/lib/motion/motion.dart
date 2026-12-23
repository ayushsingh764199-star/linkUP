import 'dart:math' as math;
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/device.dart';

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

  bool get blur => Device.power != Power.light && tier.index >= MotionTier.high.index && !reduced;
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
  static int _janky = 0, _frames = 0, _badRounds = 0;
  static bool _downgraded = false;

  /// Call once at startup.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _userReduced = prefs.getBool('reduce_effects') ?? false;

    // 1. On Android, MainActivity asks for the screen's fastest mode (see .github/workflows/ci.yml).
    // 2. Read the screen's refresh rate.
    _readScreen();
    _osReduced = PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
    _apply();

    // 3. Watch real frame times. If the phone keeps missing frames, quietly drop to "low".
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void _onTimings(List<FrameTiming> timings) {
    _readScreen(); // phones change speed: 120 Hz after start-up, 60 Hz in battery saver
    if (_downgraded) return;
    final budgetUs = 1e6 / _screenHz;
    for (final t in timings) {
      _frames++;
      // Building and drawing overlap, so a frame is late only if ONE of them takes too long.
      // (Adding them up would call healthy 120 Hz phones slow.)
      if (math.max(t.buildDuration.inMicroseconds, t.rasterDuration.inMicroseconds) > budgetUs * 1.3) _janky++;
    }
    if (_frames >= 240) {
      _badRounds = _janky / _frames > .25 ? _badRounds + 1 : 0;
      if (_badRounds >= 3) {
        _downgraded = true; // slow for three rounds in a row, so not just start-up or one heavy screen
        _apply();
      }
      _frames = 0;
      _janky = 0;
    }
  }

  static void _readScreen() {
    try {
      final displays = PlatformDispatcher.instance.displays;
      final hz = displays.isEmpty ? 0.0 : displays.first.refreshRate;
      if (hz > 0 && (hz - _screenHz).abs() > 1) {
        _screenHz = hz;
        _frames = _janky = 0;
        _apply();
      }
    } catch (_) {}
  }

  /// Videos play by themselves unless the user asked for fewer effects. The phone's video chip
  /// does that work, so it's fine on slower phones too.
  static final videosPlaying = ValueNotifier<int>(0);

  static bool get autoplay => !_userReduced && !_osReduced && !Device.resting && !Device.dataSaver;

  /// Called when the phone's state changes (battery saver, heat, Data Saver).
  static void refresh() => _apply();

  static void _apply() {
    MotionTier tier;
    if (_userReduced || _downgraded || Device.resting || _screenHz < 50) {
      tier = MotionTier.low;
    } else if (Device.power == Power.light) {
      tier = MotionTier.normal; // small phone with a fast screen: smooth beats fancy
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
    _badRounds = 0;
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
