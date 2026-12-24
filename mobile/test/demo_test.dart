// The demo must answer like the real server: same fields, and the main actions work.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:linkup/core/api.dart';
import 'package:linkup/core/demo.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fields the real answer has and the demo's doesn't.
List<String> missing(Object? real, Object? demo, String at) {
  if (real is Map && demo is Map) {
    if (RegExp(r'(people|read_up_to|reactions|data)$').hasMatch(at)) return [];
    return [
      for (final k in real.keys)
        if (!demo.containsKey(k)) '$at.$k' else ...missing(real[k], demo[k], '$at.$k'),
    ];
  }
  if (real is List && demo is List && real.isNotEmpty && demo.isNotEmpty) return missing(real.first, demo.first, '$at[]');
  if (real != null && demo != null && real is! num && real.runtimeType.toString().replaceAll('_', '') != demo.runtimeType.toString().replaceAll('_', '') && (real is Map || real is List || real is String || real is bool)) {
    if ((real is Map) != (demo is Map) || (real is List) != (demo is List) || (real is String) != (demo is String)) return ['$at has another type'];
  }
  return [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null; // real network, but only to 127.0.0.1

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Demo.start();
    Api.serverOverride = Demo.url;
    Api.token = Demo.token;
  });
  tearDown(() async {
    await Demo.stop();
    Api.token = null;
    Api.serverOverride = null;
  });

  test('answers have the same fields as the real server', () async {
    final real = jsonDecode(File('test/answers.json').readAsStringSync()) as Map<String, dynamic>;
    final feed = await Api.get('/feed') as List;
    final problems = <String>[];
    for (final e in real.entries.where((e) => e.key.startsWith('GET '))) {
      final path = e.key.substring(4).replaceFirst('/posts/1', '/posts/${feed.first['id']}');
      problems.addAll(missing(e.value, await Api.get(path), e.key));
    }
    expect(problems, isEmpty);
  });

  test('nobody gets in without the token', () async {
    Api.token = 'wrong';
    await expectLater(Api.get('/squads'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
  });

  test('every sample picture and the video load', () async {
    final urls = <String>{};
    void walk(Object? x) {
      if (x is Map) x.values.forEach(walk);
      if (x is List) x.forEach(walk);
      if (x is String && x.startsWith('/media/')) urls.add(x);
    }

    for (final p in ['/feed', '/squads', '/plans/1/media', '/plans/4/media', '/plans/5/media', '/memories', '/squads/1/wrapped', '/users/suggested']) {
      walk(await Api.get(p));
    }
    expect(urls.length, greaterThan(12));
    for (final u in urls) {
      expect((await Api.download(u)).length, greaterThan(2000), reason: u);
    }
    final c = HttpClient();
    final r = await (await c.getUrl(Uri.parse('${Demo.url}/media/demo/waves.mp4'))..headers.set('range', 'bytes=100-199')).close();
    expect(r.statusCode, 206);
    expect((await r.expand((b) => b).toList()).length, 100);
    c.close();
  });

  test('chat: a friend types and answers', () async {
    final w = await WebSocket.connect('${Demo.url.replaceFirst('http', 'ws')}/ws');
    w.add(jsonEncode({'type': 'auth', 'token': Demo.token}));
    final got = <Map>[];
    w.listen((e) => got.add(jsonDecode('$e') as Map));
    await Future.delayed(const Duration(milliseconds: 200));
    await Api.post('/squads/1/messages', {'text': 'hey'});
    await Future.delayed(const Duration(seconds: 4));
    final types = got.map((e) => e['type']).toList();
    expect(types.first, 'ready');
    expect(types, containsAll(['message', 'typing', 'read']));
    expect(got.where((e) => e['type'] == 'message').last['message']['user']['id'], isNot(Demo.me));
    await w.close();
  });

  test('plans, money, likes, squads and photos change', () async {
    final p = await Api.post('/squads/1/plans', {'title': 'Pani puri', 'options': ['Fri', 'Sat'], 'checklist': ['Cash']}) as Map;
    final voted = await Api.post('/plans/${p['id']}/options/${p['poll']['options'][0]['id']}/vote') as Map;
    expect(voted['poll']['options'][0]['voted'], true);
    expect((await Api.patch('/checklist/${p['checklist'][0]['id']}', {'claim': true}))['checklist'][0]['claimed_by']['id'], Demo.me);

    final before = await Api.get('/squads/1/balances') as Map;
    await Api.post('/squads/1/expenses', {'description': 'Snacks', 'amount_paise': 10001, 'paid_by': 1, 'split': 'equal', 'participants': [1, 2, 3], 'values': {}});
    final after = await Api.get('/squads/1/balances') as Map;
    expect(after['total_paise'], before['total_paise'] + 10001);
    expect((after['members'] as List).fold<int>(0, (a, m) => a + (m['net_paise'] as int)), 0);

    final id = (await Api.get('/feed') as List).first['id'];
    expect((await Api.post('/posts/$id/like'))['liked'], true);

    final f = XFile('assets/demo/chai.jpg');
    final up = await Api.upload('/plans/1/media', [f]) as List;
    expect([up.first['width'], up.first['height']], [900, 1100]);
    expect(await Api.download(up.first['url'] as String), await f.readAsBytes());

    final s = await Api.post('/squads', {'name': 'New', 'emoji': '🔥'}) as Map;
    for (final x in ['', '/plans', '/messages', '/balances', '/expenses', '/fun', '/fun-polls', '/wrapped']) {
      await Api.get('/squads/${s['id']}$x');
    }
  });
}
