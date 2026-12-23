import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import 'api.dart';

/// Finds this phone's position, and shares it with one plan at a time while the app is open.
class LiveShare {
  /// The plan we're sharing with right now, or null.
  static final planId = ValueNotifier<int?>(null);
  static Timer? _timer;

  static Future<Position> where() async {
    if (!await Geolocator.isLocationServiceEnabled()) throw ApiException(0, 'Turn on location on your phone first');
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) {
      throw ApiException(0, 'LinkUp needs permission to use your location');
    }
    try {
      return await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)));
    } catch (_) {
      throw ApiException(0, "Couldn't find where you are. Try again outside.");
    }
  }

  static Future<void> start(int plan) async {
    await _send(plan); // throws if not allowed, so we never show "sharing" when we aren't
    _timer?.cancel();
    planId.value = plan;
    _timer = Timer.periodic(const Duration(seconds: 60), (_) async {
      try {
        await _send(plan);
      } on ApiException catch (e) {
        if (e.status >= 400) _halt(); // the plan is over, or we left the squad
      } catch (_) {}
    });
  }

  static Future<void> _send(int plan) async {
    final p = await where();
    await Api.put('/plans/$plan/location', {'lat': p.latitude, 'lon': p.longitude});
  }

  static void _halt() {
    _timer?.cancel();
    _timer = null;
    planId.value = null;
  }

  static Future<void> stop() async {
    final plan = planId.value;
    _halt();
    if (plan != null) await Api.delete('/plans/$plan/location');
  }
}
