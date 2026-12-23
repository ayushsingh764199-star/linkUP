// Opens the real screens on many phone sizes and fails if anything is cut off or runs over the edge.
// answers.json holds server answers recorded from a test server with made-up people.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:linkup/core/api.dart';
import 'package:linkup/core/device.dart';
import 'package:linkup/core/live.dart';
import 'package:linkup/core/prefs.dart';
import 'package:linkup/core/session.dart';
import 'package:linkup/core/theme.dart';
import 'package:linkup/motion/motion.dart';
import 'package:linkup/screens/auth_screen.dart';
import 'package:linkup/screens/create_post_screen.dart';
import 'package:linkup/screens/discover_screen.dart';
import 'package:linkup/screens/dump_screen.dart';
import 'package:linkup/screens/edit_profile_screen.dart';
import 'package:linkup/screens/intro_screen.dart';
import 'package:linkup/screens/money_view.dart';
import 'package:linkup/screens/notifications_screen.dart';
import 'package:linkup/screens/plan_screen.dart';
import 'package:linkup/screens/profile_screen.dart';
import 'package:linkup/screens/settings_screen.dart';
import 'package:linkup/screens/shell.dart';
import 'package:linkup/screens/squad_screen.dart';
import 'package:linkup/screens/wrapped_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';

const phones = {
  'very small': Size(320, 568),
  'budget': Size(360, 640),
  'common': Size(393, 852),
  'large': Size(430, 932),
  'sideways': Size(800, 360),
  'open foldable': Size(673, 841),
  'tablet': Size(800, 1280),
};

void main() {
  final answers = jsonDecode(File('test/answers.json').readAsStringSync()) as Map<String, dynamic>;

  setUpAll(() async {
    // Real letter widths; the test font is far wider than ours.
    for (final (family, files) in [
      ('Body', ['InstrumentSans-Regular', 'InstrumentSans-Medium', 'InstrumentSans-SemiBold', 'InstrumentSans-Bold']),
      ('Display', ['BricolageGrotesque-Bold', 'BricolageGrotesque-ExtraBold']),
      ('Hindi', ['MuktaHindi-Regular', 'MuktaHindi-Bold']),
    ]) {
      final l = FontLoader(family);
      for (final f in files) {
        l.addFont(Future.value(ByteData.sublistView(File('fonts/$f.ttf').readAsBytesSync())));
      }
      await l.load();
    }
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Prefs.mode = 'light';
    Api.token = 'token';
    Session.me.value = Map<String, dynamic>.from(answers['me'] as Map);
  });
  tearDown(() => Device.update({}));

  final screens = <String, Widget Function()>{
    'intro': () => IntroScreen(onDone: () {}),
    'login': () => const AuthScreen(),
    'home and tabs': () => const Shell(),
    'squad chat': () => const SquadScreen(squadId: 1),
    'squad plans': () => const SquadScreen(squadId: 1, initialTab: 1),
    'squad money': () => const SquadScreen(squadId: 1, initialTab: 2),
    'squad fun': () => const SquadScreen(squadId: 1, initialTab: 3),
    'plan': () => const PlanScreen(planId: 1),
    'photos': () => DumpScreen(plan: Map<String, dynamic>.from(answers['GET /plans/1'] as Map)),
    'money': () => const MoneyScreen(squadId: 1),
    'profile': () => const ProfileScreen(username: 'meera'),
    'edit profile': () => const EditProfileScreen(),
    'settings': () => const SettingsScreen(),
    'discover': () => const DiscoverScreen(),
    'notifications': () => const NotificationsScreen(),
    'wrapped': () => const WrappedScreen(squadId: 1),
    'new post': () => const CreatePostScreen(),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    testWidgets('$name fits every phone', (t) async {
      final broken = <String>{};
      await http.runWithClient(() async {
        for (final MapEntry(key: phone, value: size) in phones.entries) {
          for (final (lang, scale) in [('en', 1.0), ('en', 1.4), ('hi', 1.0), ('hi', 1.4)]) {
            Prefs.lang = lang;
            t.view.devicePixelRatio = 1;
            t.view.physicalSize = size;
            final old = FlutterError.onError;
            FlutterError.onError = (d) {
              final text = d.toString();
              if (text.contains('HTTP request failed')) return; // photos don't load in tests
              final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(text)?.group(0) ?? '';
              broken.add('$phone ${size.width.round()}x${size.height.round()} $lang ×$scale: ${d.exceptionAsString().split('\n').first} $where');
            };
            await t.pumpWidget(MaterialApp(
              key: UniqueKey(),
              theme: linkupTheme(),
              home: MediaQuery.withClampedTextScaling(minScaleFactor: scale, maxScaleFactor: scale, child: Frame(color: C.bg, child: screen())),
            ));
            for (var i = 0; i < 12; i++) {
              await t.pump(const Duration(milliseconds: 250));
            }
            await t.pumpWidget(const SizedBox());
            Live.disconnect();
            await t.pump(const Duration(seconds: 6));
            FlutterError.onError = old;
          }
        }
      }, () => MockClient((r) async {
            final a = answers['${r.method} ${r.url.path}'];
            return http.Response(jsonEncode(a ?? {'detail': 'Not found'}), a == null ? 404 : 200,
                headers: {'content-type': 'application/json; charset=utf-8'});
          }));
      t.view.reset();
      Prefs.lang = 'en';
      expect(broken, isEmpty, reason: '\n${broken.join('\n')}\n');
    });
  }

  TestWidgetsFlutterBinding.ensureInitialized();
  group('effects follow the phone', () {
    test('memory', () {
      Device.update({'ramMb': 1900, 'cores': 8});
      expect(Device.power, Power.light);
      expect(PaintingBinding.instance.imageCache.maximumSizeBytes, 40 << 20);
      Device.update({'ramMb': 3700, 'cores': 8});
      expect(Device.power, Power.medium);
      Device.update({'ramMb': 7600, 'cores': 8});
      expect(Device.power, Power.strong);
      Device.update({}); // unknown phone
      expect(Device.power, Power.medium);
    });
    test('battery saver, heat and Data Saver', () {
      expect(Motion.autoplay, isTrue);
      Device.update({'ramMb': 7600, 'cores': 8, 'saver': true});
      expect(Motion.s.tier, MotionTier.low);
      expect(Motion.autoplay, isFalse);
      Device.update({'ramMb': 7600, 'cores': 8, 'hot': true});
      expect(Motion.s.tier, MotionTier.low);
      Device.update({'ramMb': 7600, 'cores': 8, 'dataSaver': true});
      expect(Motion.s.tier, isNot(MotionTier.low)); // effects are fine, only videos wait
      expect(Motion.autoplay, isFalse);
      Device.update({'ramMb': 7600, 'cores': 8});
      expect(Motion.autoplay, isTrue);
    });
  });
}
