#!/bin/bash
cd mobile
mv tour_src integration_test; mv integration_test/tour_test.txt integration_test/tour_test.dart; mkdir -p /tmp/shots; adb logcat -c
( flutter test integration_test/tour_test.dart -d emulator-5554 2>&1 | tee /tmp/shots/tour.log ) &
T=$!
while kill -0 $T 2>/dev/null; do
  while read -r n; do [ -f /tmp/shots/$n.png ] || adb exec-out screencap -p > /tmp/shots/$n.png; done < <(grep -oE 'SHOT [a-z-]+' /tmp/shots/tour.log 2>/dev/null | cut -d' ' -f2)
  sleep .4
done
# The exact file people download: does it open?
adb uninstall com.example.linkup; adb install -r build/app/outputs/flutter-apk/app-release.apk
adb logcat -c; adb shell monkey -p com.example.linkup 1; sleep 14; adb exec-out screencap -p > /tmp/shots/release.png
adb logcat -d | grep -E "FATAL|AndroidRuntime|E flutter" | head -20 > /tmp/shots/crash.log
adb shell pidof com.example.linkup > /tmp/shots/pid.log
exit 0
