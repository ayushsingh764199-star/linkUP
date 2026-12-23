// Flutter tests. Run:  flutter test
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:linkup/core/api.dart';
import 'package:linkup/core/format.dart';
import 'package:linkup/core/lang.dart';
import 'package:linkup/core/prefs.dart';
import 'package:linkup/core/redraw.dart';
import 'package:linkup/core/session.dart';
import 'package:linkup/core/theme.dart';
import 'package:linkup/motion/extras.dart';
import 'package:linkup/motion/motion.dart';
import 'package:linkup/screens/fun_view.dart';
import 'package:linkup/screens/intro_screen.dart';
import 'package:linkup/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Runs [body] with a pretend server that answers from [answers] ("GET /feed": ...).
Future<void> withServer(Map<String, Object> answers, Future<void> Function() body, {bool down = false}) =>
    http.runWithClient(
      body,
      () => MockClient((r) async {
        if (down) throw http.ClientException('no internet');
        final a = answers['${r.method} ${r.url.path}'];
        return http.Response(jsonEncode(a ?? {'detail': 'Not found'}), a == null ? 404 : 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Prefs.mode = 'light';
    Prefs.accent = 'blue';
    Prefs.lang = 'en';
    Api.offline.value = false;
    Api.token = 'token';
  });

  group('money formatting', () {
    test('Indian digit grouping', () {
      expect(rupees(12345600), '₹1,23,456');
      expect(rupees(25050), '₹250.50');
      expect(rupees(-34000), '-₹340');
    });
    test('parsing what people type', () {
      expect(parsePaise('250.5'), 25050);
      expect(parsePaise('₹1,200'), 120000);
      expect(parsePaise('abc'), isNull);
    });
  });

  group('motion tiers', () {
    test('slow phones get shorter animations, reduced motion gets none', () {
      const low = MotionSpec(MotionTier.low, 30);
      const ultra = MotionSpec(MotionTier.ultra, 120);
      const reduced = MotionSpec(MotionTier.ultra, 120, reduced: true);
      expect(low.d(1000).inMilliseconds, 600);
      expect(ultra.d(1000).inMilliseconds, 1000);
      expect(reduced.d(1000), Duration.zero);
      expect(low.confetti, isFalse);
      expect(ultra.blur, isTrue);
    });
  });

  test('emoji-only messages are recognised', () {
    expect(onlyEmoji('😂'), '😂');
    expect(onlyEmoji(' 🔥🔥 '), '🔥');
    expect(onlyEmoji('❤️'), '❤️');
    for (final no in ['lol 😂', '123', '', 'ok', '😂😂😂😂']) {
      expect(onlyEmoji(no), isNull, reason: no);
    }
  });

  test('text stays readable in every theme and colour', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
      return x > y ? x / y : y / x;
    }

    for (final mode in ['light', 'dark']) {
      Prefs.mode = mode;
      for (final text in [C.ink, C.sub, C.muted]) {
        for (final back in [C.bg, C.card, C.tint, C.cloud, C.field]) {
          expect(contrast(text, back), greaterThan(4.5), reason: '$mode $text on $back');
        }
      }
      expect(contrast(C.card, C.ink), greaterThan(4.5)); // chosen option
      expect(contrast(Colors.white, C.edge), mode == 'dark' ? greaterThan(4.5) : anything); // chosen tab
      expect(contrast(Colors.white, C.night), greaterThan(4.5));
      expect(contrast(C.green, C.greenBg), greaterThan(4.5));
      expect(contrast(C.err, C.errBg), greaterThan(4.5));
      for (final accent in C.accents.keys) {
        Prefs.accent = accent;
        expect(contrast(Colors.white, C.blue), greaterThan(3), reason: '$mode $accent button text');
        expect(contrast(C.blue, C.bg), greaterThan(3), reason: '$mode $accent on page');
      }
    }
  });

  test('Hindi falls back to English for missing text', () {
    Prefs.lang = 'hi';
    expect(tr('Settings'), 'सेटिंग्स');
    expect(tr('Some user text'), 'Some user text');
  });

  test('saved copies are shown offline, but never for other pages', () async {
    await withServer({
      'GET /squads': [
        {'id': 1}
      ]
    }, () => Api.get('/squads'));
    await withServer({}, () async {
      expect(await Api.get('/squads'), [
        {'id': 1}
      ]);
      expect(Api.offline.value, isTrue);
      await expectLater(Api.get('/users/search'), throwsA(isA<ApiException>()));
    }, down: true);
  });

  testWidgets('settings: dark mode and Hindi switch at once', (t) async {
    Session.me.value = {'id': 1, 'name': 'Aarav', 'username': 'aarav', 'muted': [], 'two_step': false};
    await withServer({
      'GET /config': {
        'features': {},
        'plus': {'active': true, 'billing_on': false}
      }
    }, () async {
      await t.pumpWidget(Redraw(builder: (_) => const MaterialApp(home: SettingsScreen())));
      await t.pump(const Duration(seconds: 2));
      await t.tap(find.text('Dark'));
      await t.pump(const Duration(seconds: 1));
      expect(C.dark, isTrue);
      await t.tap(find.text('हिन्दी'));
      await t.pump(const Duration(seconds: 1));
      expect(find.text('भाषा'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('fun tab hides results until you vote', (t) async {
    final aarav = {'id': 1, 'name': 'Aarav', 'username': 'aarav', 'avatar': null};
    Map<String, Object?> poll(int? vote) => {
          'id': 5,
          'question': 'Who is late?',
          'total': vote == null ? 0 : 1,
          'my_vote': vote,
          'can_delete': false,
          'people': [
            {...aarav, 'votes': vote == null ? null : 1}
          ]
        };
    await withServer({
      'GET /squads/1/fun': {
        'streak': 3,
        'longest_streak': 4,
        'hangouts': 5,
        'badges': [
          {'emoji': '📸', 'title': 'Paparazzi', 'why': 'Added the most photos', 'user': aarav}
        ],
        'leaderboard': [
          {'user': aarav, 'points': 40}
        ]
      },
      'GET /squads/1/fun-polls': [poll(null)],
      'POST /fun-polls/5/vote': poll(1),
    }, () async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: FunView(squad: {'id': 1, 'my_role': 'admin'}))));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 400));
      }
      expect(find.text('Vote to see the results'), findsOneWidget);
      await t.tap(find.text('Aarav').first);
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 400));
      }
      expect(find.text('Aarav · 1'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  testWidgets('intro: three moving scenes, then done', (t) async {
    var done = 0;
    await t.pumpWidget(MaterialApp(home: IntroScreen(onDone: () => done++)));
    for (final title in ['Plan it.', 'Split it.', 'Dump it.']) {
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 450)); // through one whole loop
      }
      expect(find.text(title), findsOneWidget);
      expect(done, 0);
      await t.tap(find.text(title == 'Dump it.' ? "Let's go" : 'Next'));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(done, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('effects run and clean up', (t) async {
    final rain = GlobalKey<EmojiRainState>();
    await t.pumpWidget(MaterialApp(
      home: LinkField(
        color: Colors.black,
        line: Colors.white,
        child: Stack(children: [
          const Center(child: StoryRing(child: SizedBox(width: 60, height: 80))),
          Positioned.fill(child: EmojiRain(key: rain)),
        ]),
      ),
    ));
    rain.currentState!.fire('🔥');
    await t.pump(const Duration(milliseconds: 900));
    rain.currentState!.fire('😂');
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });
}
