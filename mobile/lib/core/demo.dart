// Demo mode: a small pretend LinkUp server that runs inside the app itself, so anyone can
// try every screen without an account, a server or internet. The people are made up, nothing
// leaves the phone, and it all starts fresh when the app restarts.
//
// It listens on 127.0.0.1 (this phone only) and wants a random token, like the real server.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show decodeImageFromList;

typedef J = Map<String, dynamic>;

class _Err implements Exception {
  final int status;
  final String message;
  _Err(this.status, this.message);
}

class Demo {
  static HttpServer? _server;
  static String token = '';
  static String get url => 'http://127.0.0.1:${_server!.port}';
  static bool get running => _server != null;

  static final _sockets = <WebSocket>[];
  static final _timers = <Timer>[];
  static final _rnd = Random.secure();

  static Future<void> start() async {
    if (_server != null) return;
    token = base64Url.encode(List.generate(24, (_) => _rnd.nextInt(256)));
    _seed();
    final s = _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    s.listen((r) => _handle(r).catchError((_) {}));
  }

  static Future<void> stop() async {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    for (final w in [..._sockets]) {
      w.close().ignore();
    }
    _sockets.clear();
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  static J login() => {'token': token, 'user': _me()};

  // ───────── Sample data ─────────
  static const me = 1;
  static int _id = 1000;
  static int _next() => ++_id;

  static final _users = <int, J>{};
  static final _follows = <(int, int)>{};
  static final _blocked = <int>{};
  static final _squads = <J>[], _plans = <J>[], _msgs = <J>[], _expenses = <J>[], _settled = <J>[];
  static final _posts = <J>[], _comments = <J>[], _media = <J>[], _polls = <J>[], _notes = <J>[], _spots = <J>[];
  static final _files = <String, Uint8List>{};
  static final _reads = <int, Map<String, int>>{};
  static List _muted = [];

  static String _iso(DateTime d) => d.toUtc().toIso8601String();
  static String _ago({int days = 0, int hours = 0, int min = 0}) =>
      _iso(DateTime.now().subtract(Duration(days: days, hours: hours, minutes: min)));
  static String _at(int days, int hour, [int min = 0]) {
    final n = DateTime.now();
    return _iso(DateTime(n.year, n.month, n.day + days, hour, min));
  }

  static String _pic(String name) => '/media/demo/$name.jpg';

  static void _seed() {
    for (final l in [_squads, _plans, _msgs, _expenses, _settled, _posts, _comments, _media, _polls, _notes, _spots]) {
      l.clear();
    }
    _users.clear();
    _follows.clear();
    _blocked.clear();
    _files.clear();
    _reads.clear();
    _muted = [];
    _id = 1000;

    for (final (i, u, n, bio) in const [
      (1, 'aarav', 'Aarav', 'always free on Sundays'),
      (2, 'meera', 'Meera', 'chai first, plans later ☕'),
      (3, 'zoya', 'Zoya', 'taking photos of everything'),
      (4, 'kabir', 'Kabir', 'will be 10 minutes late'),
      (5, 'tara', 'Tara', 'window seat, always'),
      (6, 'dev', 'Dev', 'football, food, repeat'),
    ]) {
      _users[i] = {'id': i, 'username': u, 'name': n, 'avatar': _pic(u), 'bio': bio, 'upi_id': i == 2 ? 'meera@example' : null};
    }
    _follows.addAll([(1, 2), (1, 3), (1, 4), (2, 1), (3, 1), (4, 1), (5, 1), (2, 3), (3, 2), (6, 4)]);

    void squad(int id, String name, String emoji, String color, String code, List<int> who) => _squads.add({
          'id': id, 'name': name, 'emoji': emoji, 'invite_code': code, 'color': color, 'muted': false,
          'roles': {for (final u in who) u: u == who.first ? 'admin' : 'member'},
        });
    squad(1, 'Goa Gang', '🏖️', 'blue', 'GQA7XK', [1, 2, 3, 4]);
    squad(2, 'Sunday Football', '⚽', 'mint', 'BALL9K', [1, 6, 4, 5]);
    squad(3, 'Flat 402', '🏠', 'sunset', 'HQME42', [2, 1, 5]);

    J plan(int id, int squad, String title, String place, String? at, int by,
            {String desc = '', String question = '', Map<String, List<int>> options = const {}, String? closes,
            List<int> yes = const [], List<int> maybe = const [], List<int> no = const [],
            List<(String, int?, bool)> items = const [], bool weekly = false}) =>
        {
          'id': id, 'squad_id': squad, 'title': title, 'description': desc, 'location': place, 'starts_at': at,
          'created_by': by, 'created_at': _ago(days: 3), 'repeat_weekly': weekly, 'question': question, 'closes_at': closes,
          'options': [for (final o in options.entries) {'id': _next(), 'label': o.key, 'voters': [...o.value]}],
          'rsvp': {for (final u in yes) u: 'in', for (final u in maybe) u: 'maybe', for (final u in no) u: 'out'},
          'items': [for (final (t, who, done) in items) {'id': _next(), 'text': t, 'by': who, 'done': done}],
        };
    final soon = DateTime.now().add(const Duration(minutes: 95));
    _plans.addAll([
      plan(1, 1, 'Beach day 🏖️', 'Palolem, Goa', _iso(soon), 2,
          desc: 'Sunset swim, then dinner at the shack.', question: 'Where do we meet?',
          options: {'Station gate 2': [3], "Meera's place": [2, 4], 'Straight at the beach': []}, closes: _iso(soon),
          yes: [2, 3], maybe: [4], items: [('Speaker', 3, true), ('Snacks', null, false), ('Sunscreen', 2, false), ('Football', null, false)]),
      plan(2, 2, 'Sunday match ⚽', 'Turf Park, Andheri', _at(3, 7), 6,
          question: 'How long?', options: {'60 minutes': [4], '90 minutes': [6, 5]}, yes: [6, 5, 4], items: [('Bibs', 6, false), ('Water', null, false)], weekly: true),
      plan(3, 3, 'Movie night 🍿', 'Flat 402', null, 5, question: 'Which day?', options: {'Friday': [5], 'Saturday': [2, 5], 'Sunday': []}, yes: [5]),
      plan(4, 1, 'Chai and gossip', 'Tapri near the college', _at(-9, 17), 2, yes: [1, 2, 3, 4]),
      plan(5, 1, 'Lake road trip 🚗', 'Pawna Lake', _at(-23, 6), 3, yes: [1, 2, 3], no: [4]),
      plan(6, 1, 'Manali trip ❄️', 'Manali', _iso(DateTime(DateTime.now().year - 1, DateTime.now().month, DateTime.now().day, 9)), 2, yes: [1, 2, 3, 4]),
    ]);

    void pics(int plan, List<(String, int)> list) {
      for (final (n, by) in list) {
        final video = n == 'waves';
        _media.insert(0, {
          'id': _next(), 'plan_id': plan, 'url': video ? '/media/demo/waves.mp4' : _pic(n), 'thumb': video ? '/media/demo/waves.mp4' : _pic(n),
          'kind': video ? 'video' : 'photo', 'width': video ? 540 : 900, 'height': video ? 674 : 1100, 'by': by, 'created_at': _ago(hours: 5),
        });
      }
    }

    pics(1, [('umbrella', 2), ('beach', 3)]);
    pics(4, [('chai', 2), ('city', 4)]);
    pics(5, [('road', 3), ('lake', 1), ('campfire', 2), ('waves', 3)]);
    pics(6, [('mountain', 2), ('campfire', 4), ('road', 3)]);

    void post(int by, String caption, List<String> names, int hours, List<int> likes) => _posts.insert(0, {
          'id': _next(), 'by': by, 'caption': caption, 'created_at': _ago(hours: hours), 'likes': {...likes},
          'media': [for (final n in names) n == 'waves' ? {'url': '/media/demo/waves.mp4', 'thumb': '/media/demo/waves.mp4', 'kind': 'video'} : {'url': _pic(n), 'thumb': _pic(n), 'kind': 'photo'}],
        });
    post(4, 'We lost 6-1. Nobody ask.', ['football'], 74, [2, 6]);
    post(1, 'Slow morning', ['lake'], 60, [2, 3]);
    post(2, 'Three cups each. No regrets ☕', ['chai', 'city'], 30, [3, 4]);
    post(3, 'Could watch this all day', ['waves'], 9, [2, 4]);
    post(3, 'Golden hour with the gang 🌅', ['beach', 'umbrella', 'campfire'], 3, [2]);
    void comment(int post, int by, String text, int hours) =>
        _comments.add({'id': _next(), 'post_id': _posts[post]['id'], 'by': by, 'text': text, 'created_at': _ago(hours: hours)});
    comment(0, 4, 'why is nobody looking at the camera 😭', 2);
    comment(0, 2, 'framing this one', 1);
    comment(4, 6, 'Rematch on Sunday', 70);

    void say(int squad, int by, String text, int min, {Map<String, List<int>> reactions = const {}, bool pin = false, int? reply}) => _msgs.add({
          'id': _next(), 'squad_id': squad, 'by': by, 'text': text, 'image': null, 'reply': reply, 'pinned': pin,
          'reactions': {for (final r in reactions.entries) r.key: [...r.value]}, 'created_at': _ago(min: min),
        });
    say(3, 5, 'Wifi bill is due on Monday', 1500);
    say(3, 2, 'added it to expenses, check your share', 1490, reactions: {'👍': [5]});
    say(2, 6, 'Turf booked for Sunday 7 am 🎉', 400, pin: true, reactions: {'🔥': [4, 5]});
    say(2, 4, '7 am?? who hurt you', 395, reactions: {'😂': [5, 6]});
    say(1, 2, 'Train is at 4:10, be there by 4', 50, pin: true);
    say(1, 3, "I'm bringing the speaker 🔊", 44, reactions: {'❤️': [2, 4]});
    say(1, 4, 'can someone pick me up', 30);
    say(1, 2, 'Kabir you live next to the station', 28, reactions: {'😂': [3]});
    say(1, 4, '@aarav pick me up at 3:30?', 6);
    for (final s in _squads) {
      final all = _msgs.where((m) => m['squad_id'] == s['id']).toList();
      _reads[s['id'] as int] = {for (final u in (s['roles'] as Map).keys) '$u': u == me ? (all.length > 2 ? all[all.length - 3]['id'] as int : all.first['id'] as int) : all.last['id'] as int};
    }

    void spent(int squad, String what, int rupees, int by, List<int> who, int days, {int? plan}) => _expenses.insert(0, {
          'id': _next(), 'squad_id': squad, 'description': what, 'amount_paise': rupees * 100, 'by': by, 'plan_id': plan,
          'created_at': _ago(days: days), 'shares': _split(rupees * 100, {for (final u in who) u: 1}),
        });
    spent(1, 'Petrol', 1800, 3, [1, 2, 3], 23, plan: 5);
    spent(1, 'Dinner at the shack', 2400, 2, [1, 2, 3, 4], 9, plan: 4);
    spent(1, 'Train tickets', 640, 1, [1, 2, 3, 4], 1, plan: 1);
    spent(2, 'Turf booking', 1600, 6, [1, 4, 5, 6], 4);
    spent(3, 'Wifi', 999, 2, [1, 2, 5], 1);
    spent(3, 'Groceries', 1450, 1, [1, 2, 5], 2);

    _polls.addAll([
      {'id': 1, 'squad_id': 1, 'question': "Who's most likely to miss the train?", 'by': 3, 'created_at': _ago(hours: 20), 'votes': {2: 4, 3: 4, 4: 2}},
      {'id': 2, 'squad_id': 1, 'question': 'Who takes the longest to get ready?', 'by': 2, 'created_at': _ago(days: 2), 'votes': {2: 3, 4: 3}},
    ]);
    _spots.add({'plan_id': 1, 'user': 2, 'lat': 15.0100, 'lon': 74.0232, 'updated_at': _ago(min: 1)});

    void note(String kind, String title, String body, J data, int min, {bool read = false}) =>
        _notes.add({'id': _next(), 'kind': kind, 'title': title, 'body': body, 'data': data, 'read': read, 'created_at': _ago(min: min)});
    note('mention', 'Kabir mentioned you in Goa Gang', '@aarav pick me up at 3:30?', {'screen': 'chat', 'squad_id': 1}, 6);
    note('reminder', '⏰ Beach day 🏖️ starts soon', 'Palolem, Goa', {'screen': 'plan', 'plan_id': 1}, 15);
    note('fun_poll', 'Zoya asks 👀', "Who's most likely to miss the train?", {'screen': 'squad', 'squad_id': 1, 'tab': 3}, 1200);
    note('expense', 'You owe Meera ₹333', 'Wifi', {'screen': 'money', 'squad_id': 3}, 1500, read: true);
    note('dump', 'Zoya added 2 photos 📸', 'Lake road trip 🚗', {'screen': 'dump', 'plan_id': 5}, 4000, read: true);
  }

  // ───────── Turning it into the same answers the real server gives ─────────
  static J? _u(int? id) {
    final u = _users[id];
    return u == null ? null : {'id': u['id'], 'username': u['username'], 'name': u['name'], 'avatar': u['avatar']};
  }

  static J _counts(int id) => {
        'posts': _posts.where((p) => p['by'] == id).length,
        'followers': _follows.where((f) => f.$2 == id).length,
        'following': _follows.where((f) => f.$1 == id).length,
        'squads': _squads.where((s) => (s['roles'] as Map).containsKey(id)).length,
      };

  static J _me() => {
        ..._u(me)!, 'email': 'demo@linkup.example', 'bio': _users[me]!['bio'], 'upi_id': _users[me]!['upi_id'], ..._counts(me),
        'is_admin': false, 'two_step': false, 'plus': true, 'muted': _muted, 'hidden_ids': _blocked.toList(),
      };

  static J _profile(int id) => {
        ..._u(id)!, 'bio': _users[id]!['bio'], ..._counts(id), 'is_me': id == me,
        'is_following': _follows.contains((me, id)), 'follows_you': _follows.contains((id, me)),
      };

  static J _post(J p) => {
        'id': p['id'], 'author': _u(p['by'] as int), 'caption': p['caption'], 'created_at': p['created_at'], 'media': p['media'],
        'likes': (p['likes'] as Set).length, 'liked': (p['likes'] as Set).contains(me),
        'comments': _comments.where((c) => c['post_id'] == p['id']).length, 'is_mine': p['by'] == me,
      };

  static J _comment(J c) => {'id': c['id'], 'user': _u(c['by'] as int), 'text': c['text'], 'created_at': c['created_at'], 'is_mine': c['by'] == me};

  static J _squad(J s) {
    final roles = s['roles'] as Map;
    final all = _msgs.where((m) => m['squad_id'] == s['id']).toList();
    final last = all.isEmpty ? null : all.last;
    final read = _reads[s['id']]?['$me'] ?? 0;
    return {
      'id': s['id'], 'name': s['name'], 'emoji': s['emoji'], 'invite_code': s['invite_code'], 'color': s['color'],
      'members': [for (final e in roles.entries) {..._u(e.key as int)!, 'role': e.value}],
      'online': [me, for (final u in roles.keys) if (u == 2 || u == 6) u], 'my_role': roles[me], 'muted': s['muted'],
      'plan_count': _plans.where((p) => p['squad_id'] == s['id']).length,
      'last_message': last == null ? null : {'text': '${last['text']}'.isEmpty ? '📷 Photo' : last['text'], 'by': _users[last['by']]!['name'], 'at': last['created_at']},
      'unread': all.where((m) => (m['id'] as int) > read && m['by'] != me).length,
    };
  }

  static J _plan(J p) {
    final s = _squads.firstWhere((s) => s['id'] == p['squad_id']);
    final rsvp = p['rsvp'] as Map, options = (p['options'] as List).cast<J>(), items = (p['items'] as List).cast<J>();
    final closes = p['closes_at'] == null ? null : DateTime.parse(p['closes_at'] as String);
    final closed = closes != null && closes.isBefore(DateTime.now());
    J? best;
    for (final o in options) {
      if ((o['voters'] as List).length > ((best?['voters'] as List?)?.length ?? 0)) best = o;
    }
    final people = {p['created_by'], ...rsvp.keys, ...items.map((i) => i['by']).whereType<int>()};
    return {
      'id': p['id'], 'squad': {'id': s['id'], 'name': s['name'], 'emoji': s['emoji']}, 'title': p['title'], 'description': p['description'],
      'location': p['location'], 'starts_at': p['starts_at'], 'created_by': _u(p['created_by'] as int), 'created_at': p['created_at'],
      'repeat_weekly': p['repeat_weekly'],
      'poll': {
        'question': '${p['question']}'.isEmpty ? 'Vote' : p['question'], 'closes_at': p['closes_at'], 'closed': closed,
        'winner': closed && best != null ? {'id': best['id'], 'label': best['label']} : null,
        'options': [for (final o in options) {'id': o['id'], 'label': o['label'], 'votes': (o['voters'] as List).length, 'voted': (o['voters'] as List).contains(me), 'voters': o['voters']}],
      },
      'rsvps': {for (final k in ['in', 'maybe', 'out']) k: [for (final e in rsvp.entries) if (e.value == k) e.key]},
      'my_rsvp': rsvp[me], 'people': {for (final u in people) '$u': _u(u as int)},
      'checklist': [for (final i in items) {'id': i['id'], 'text': i['text'], 'done': i['done'], 'claimed_by': _u(i['by'] as int?)}],
      'photo_count': _media.where((m) => m['plan_id'] == p['id']).length,
      'spent_paise': _expenses.where((e) => e['plan_id'] == p['id']).fold<int>(0, (a, e) => a + (e['amount_paise'] as int)),
    };
  }

  static J _message(J m) {
    final r = m['reply'] == null ? null : _msgs.where((x) => x['id'] == m['reply']).firstOrNull;
    return {
      'id': m['id'], 'squad_id': m['squad_id'], 'user': _u(m['by'] as int), 'text': m['text'], 'image': m['image'],
      'reply_to': r == null ? null : {'id': r['id'], 'text': '${r['text']}'.isEmpty ? '📷 Photo' : r['text'], 'user': _users[r['by']]!['name']},
      'pinned': m['pinned'], 'reactions': m['reactions'], 'created_at': m['created_at'],
    };
  }

  static J _expense(J e) => {
        'id': e['id'], 'description': e['description'], 'amount_paise': e['amount_paise'], 'paid_by': _u(e['by'] as int), 'plan_id': e['plan_id'],
        'created_at': e['created_at'], 'shares': [for (final s in (e['shares'] as Map).entries) {'user': _u(s.key as int), 'amount_paise': s.value}],
      };

  static J _photo(J m) => {
        for (final k in ['id', 'url', 'thumb', 'kind', 'width', 'height', 'created_at']) k: m[k],
        'uploader': _u(m['by'] as int), 'is_mine': m['by'] == me,
      };

  static J _poll(J p) {
    final votes = p['votes'] as Map;
    final s = _squads.firstWhere((s) => s['id'] == p['squad_id']);
    return {
      'id': p['id'], 'question': p['question'], 'created_at': p['created_at'], 'total': votes.length, 'my_vote': votes[me], 'can_delete': p['by'] == me,
      'people': [for (final u in (s['roles'] as Map).keys) {..._u(u as int)!, 'votes': votes[me] == null ? null : votes.values.where((v) => v == u).length}],
    };
  }

  /// Parts always add up exactly to the total (left-over paise go to the biggest fractions).
  static Map<int, int> _split(int total, Map<int, num> weights) {
    final sum = weights.values.fold<num>(0, (a, b) => a + b);
    if (sum <= 0) throw _Err(422, 'Split values must add up to more than zero');
    final raw = {for (final e in weights.entries) e.key: total * e.value / sum};
    final parts = <int, int>{for (final e in raw.entries) e.key: e.value.floor()};
    final left = total - parts.values.fold<int>(0, (a, b) => a + b);
    final order = raw.keys.toList()..sort((a, b) => (raw[b]! - parts[b]!).compareTo(raw[a]! - parts[a]!));
    for (final u in order.take(left)) {
      parts[u] = parts[u]! + 1;
    }
    return parts;
  }

  static J _balances(int squad) {
    final who = (_squads.firstWhere((s) => s['id'] == squad)['roles'] as Map).keys.cast<int>().toList();
    final net = <int, int>{for (final u in who) u: 0};
    void add(int u, int v) => net[u] = (net[u] ?? 0) + v;
    var total = 0, mine = 0;
    for (final e in _expenses.where((e) => e['squad_id'] == squad)) {
      total += e['amount_paise'] as int;
      add(e['by'] as int, e['amount_paise'] as int);
      for (final s in (e['shares'] as Map).entries) {
        add(s.key as int, -(s.value as int));
        if (s.key == me) mine += s.value as int;
      }
    }
    for (final s in _settled.where((s) => s['squad_id'] == squad)) {
      add(s['from'] as int, s['amount'] as int);
      add(s['to'] as int, -(s['amount'] as int));
    }
    final owe = [for (final e in net.entries) if (e.value < 0) [e.key, -e.value]]..sort((a, b) => b[1] - a[1]);
    final get = [for (final e in net.entries) if (e.value > 0) [e.key, e.value]]..sort((a, b) => b[1] - a[1]);
    final debts = <J>[];
    for (var i = 0, j = 0; i < owe.length && j < get.length;) {
      final pay = min(owe[i][1], get[j][1]);
      // No UPI link in the demo: these people aren't real, so no payment app should open.
      debts.add({'from': _u(owe[i][0]), 'to': _u(get[j][0]), 'amount_paise': pay, 'upi_link': null});
      owe[i][1] -= pay;
      get[j][1] -= pay;
      if (owe[i][1] == 0) i++;
      if (get[j][1] == 0) j++;
    }
    return {
      'my_net_paise': net[me] ?? 0, 'total_paise': total, 'my_share_paise': mine,
      'members': [for (final e in net.entries) {'user': _u(e.key), 'net_paise': e.value}], 'debts': debts,
    };
  }

  static J _fun(int squad) {
    final old = squad == 1;
    J badge(String e, String t, String why, int u) => {'emoji': e, 'title': t, 'why': why, 'user': _u(u)};
    final who = (_squads.firstWhere((s) => s['id'] == squad)['roles'] as Map).keys.cast<int>().toList();
    final board = [
      for (final u in who)
        {
          'user': _u(u),
          'points': _plans.where((p) => p['squad_id'] == squad && p['created_by'] == u).length * 10 +
              _plans.where((p) => p['squad_id'] == squad && (p['rsvp'] as Map)[u] == 'in').length * 5 +
              _msgs.where((m) => m['squad_id'] == squad && m['by'] == u).length,
        }
    ]..sort((a, b) => (b['points'] as int) - (a['points'] as int));
    return {
      'streak': old ? 3 : 0, 'longest_streak': old ? 5 : 0, 'hangouts': old ? 12 : 0,
      'badges': !old
          ? []
          : [
              badge('🗺️', 'The Planner', 'Made the most plans', 2), badge('🤝', 'Ride or Die', 'Showed up the most', 1),
              badge('📸', 'Paparazzi', 'Added the most photos', 3), badge('💬', 'Chatterbox', 'Sent the most messages', 4),
              badge('💸', 'The Bank', 'Paid for the most', 2),
            ],
      'leaderboard': board,
    };
  }

  static J _wrapped(int squad, int year) {
    final s = _squads.firstWhere((s) => s['id'] == squad);
    J star(int u, int n) => {'user': _u(u), 'count': n};
    final old = squad == 1 && year == DateTime.now().year;
    return {
      'year': year, 'squad': {'id': s['id'], 'name': s['name'], 'emoji': s['emoji']}, 'members': (s['roles'] as Map).length,
      'hangouts': old ? 12 : 0, 'photos': old ? 86 : 0, 'messages': old ? 1240 : 0, 'spent_paise': old ? 1864000 : 0, 'longest_streak': old ? 5 : 0,
      'busiest_month': old ? DateTime.now().month : null, 'top_emoji': old ? '😂' : null,
      'top_planner': old ? star(2, 6) : null, 'top_showed_up': old ? star(1, 11) : null, 'top_photos': old ? star(3, 41) : null, 'top_chat': old ? star(4, 512) : null,
      'pictures': old ? [for (final n in ['beach', 'campfire', 'lake', 'chai', 'road', 'mountain']) _pic(n)] : [],
    };
  }

  // ───────── Friends who answer back ─────────
  static void _push(J event) {
    final text = jsonEncode(event);
    for (final w in [..._sockets]) {
      try {
        w.add(text);
      } catch (_) {}
    }
  }

  static void _later(int ms, void Function() run) {
    late final Timer t;
    t = Timer(Duration(milliseconds: ms), () {
      _timers.remove(t);
      if (_server != null) run();
    });
    _timers.add(t);
  }

  static void _note(String kind, String title, String body, J data) {
    final n = {'id': _next(), 'kind': kind, 'title': title, 'body': body, 'data': data, 'read': false, 'created_at': _iso(DateTime.now())};
    _notes.insert(0, n);
    _push({'type': 'notification', 'notification': n});
  }

  static List<int> _friends(int squad) => [
        for (final u in (_squads.where((s) => s['id'] == squad).firstOrNull?['roles'] as Map? ?? const {}).keys)
          if (u != me && !_blocked.contains(u)) u as int
      ];

  static J _say(int squad, int by, String text, {String? image, int? reply}) {
    final m = <String, dynamic>{
      'id': _next(), 'squad_id': squad, 'by': by, 'text': text, 'image': image, 'reply': reply, 'pinned': false,
      'reactions': <String, dynamic>{}, 'created_at': _iso(DateTime.now()),
    };
    _msgs.add(m);
    (_reads[squad] ??= {})['$by'] = m['id'] as int;
    _push({'type': 'message', 'message': _message(m)});
    return m;
  }

  static void _answer(int squad, J mine) {
    final who = _friends(squad);
    if (who.isEmpty) return;
    final by = who[_rnd.nextInt(who.length)];
    final t = '${mine['text']}'.toLowerCase();
    bool has(List<String> words) => words.any(t.contains);
    final text = '${mine['text']}'.isEmpty
        ? 'okay this photo is so good 😍'
        : has(['hi', 'hey', 'hello', 'yo']) && t.length < 14
            ? 'heyyy 👋'
            : has(['when', 'time', 'kab'])
                ? "check the plan, it's all there"
                : has(['money', 'pay', '₹', 'owe', 'paisa'])
                    ? 'just add it to expenses, LinkUp will split it'
                    : t.contains('?')
                        ? ['yes!! 100%', 'hmm let me check', 'I say yes'][_rnd.nextInt(3)]
                        : ["I'm in 🙌", 'haha sahi hai', 'okay done ✅', 'bet'][_rnd.nextInt(4)];
    _later(600, () {
      for (final u in who) {
        (_reads[squad] ??= {})['$u'] = mine['id'] as int;
        _push({'type': 'read', 'squad_id': squad, 'user_id': u, 'message_id': mine['id']});
      }
    });
    _later(1300, () => _push({'type': 'typing', 'squad_id': squad, 'user': _u(by)}));
    _later(3000, () => _say(squad, by, text));
    if (_rnd.nextInt(3) == 0) {
      _later(4200, () {
        ((mine['reactions'] as Map)['❤️'] ??= <dynamic>[]).add(who.last);
        _push({'type': 'message_updated', 'message': _message(mine)});
      });
    }
  }

  static void _planChanged(J p) => _push({'type': 'plan_updated', 'plan_id': p['id'], 'squad_id': p['squad_id']});

  /// After you make a plan, friends vote and say they're coming.
  static void _react(J p) {
    var wait = 3500;
    for (final u in _friends(p['squad_id'] as int)) {
      _later(wait, () {
        if (!_plans.contains(p)) return;
        (p['rsvp'] as Map)[u] = u == 4 ? 'maybe' : 'in';
        final o = p['options'] as List;
        if (o.isNotEmpty) ((o[_rnd.nextInt(o.length)] as Map)['voters'] as List).add(u);
        _planChanged(p);
        if (u != 4) _note('plan_new', "${_users[u]!['name']} is in 🙌", '${p['title']}', {'screen': 'plan', 'plan_id': p['id']});
      });
      wait += 3500;
    }
  }

  // ───────── The server ─────────
  static Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path;
    if (path == '/ws') return _socket(r);
    if (path.startsWith('/media/') && r.method == 'GET') return _file(r);
    Object? body;
    var status = 200;
    try {
      if (path == '/terms' || path == '/privacy') {
        r.response.headers.contentType = ContentType.html;
        r.response.write('<meta name=viewport content="width=device-width"><p style="font:18px sans-serif;margin:24px">This is the demo. The full page is on the real LinkUp server.');
        return await r.response.close();
      }
      if (r.headers.value('authorization') != 'Bearer $token') throw _Err(401, 'Log in first');
      if (path.endsWith('/expenses.csv')) {
        final squad = int.parse(r.uri.pathSegments[1]);
        r.response.headers.contentType = ContentType('text', 'csv', charset: 'utf-8');
        r.response.write('\ufeffWhat,Paid by,Total (INR)\r\n');
        for (final e in _expenses.where((e) => e['squad_id'] == squad)) {
          final what = '${e['description']}'.replaceAll('"', '""');
          // A quote in front stops Excel from running the text as a formula.
          r.response.write('"${RegExp(r'^[=+\-@]').hasMatch(what) ? "'" : ''}$what","${_users[e['by']]!['name']}",${((e['amount_paise'] as int) / 100).toStringAsFixed(2)}\r\n');
        }
        return await r.response.close();
      }
      final type = r.headers.contentType;
      var data = <String, dynamic>{};
      var files = <J>[];
      if (r.method != 'GET') {
        final raw = await _read(r);
        if (type?.mimeType == 'multipart/form-data') {
          (data, files) = await _form(raw, type!.parameters['boundary'] ?? '');
        } else if (raw.isNotEmpty) {
          final j = jsonDecode(utf8.decode(raw));
          if (j is Map) data = Map<String, dynamic>.from(j);
        }
      }
      body = _route(r.method, r.uri.pathSegments, r.uri.queryParameters, data, files);
    } on _Err catch (e) {
      status = e.status;
      body = {'detail': e.message};
    } catch (e) {
      status = 500;
      body = {'detail': "That didn't work in the demo"};
    }
    r.response.statusCode = status;
    r.response.headers.contentType = ContentType.json;
    r.response.write(jsonEncode(body, toEncodable: (o) => o is Set ? o.toList() : '$o'));
    await r.response.close();
  }

  static Future<Uint8List> _read(HttpRequest r) async {
    final b = BytesBuilder(copy: false);
    await for (final part in r) {
      b.add(part);
      if (b.length > 80 << 20) throw _Err(413, 'That file is too big for the demo (80 MB max)');
    }
    return b.takeBytes();
  }

  static int _find(Uint8List a, List<int> what, int from) {
    outer:
    for (var i = from; i <= a.length - what.length; i++) {
      for (var j = 0; j < what.length; j++) {
        if (a[i + j] != what[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  static Future<(J, List<J>)> _form(Uint8List raw, String boundary) async {
    final mark = ascii.encode('--$boundary'), gap = ascii.encode('\r\n\r\n');
    final data = <String, dynamic>{}, files = <J>[];
    var at = _find(raw, mark, 0);
    while (at >= 0) {
      final start = at + mark.length, end = _find(raw, mark, start);
      if (end < 0) break;
      final head = _find(raw, gap, start);
      if (head > 0 && head < end) {
        final h = utf8.decode(raw.sublist(start, head), allowMalformed: true);
        final bytes = Uint8List.sublistView(raw, head + 4, max(head + 4, end - 2));
        final name = RegExp('name="([^"]*)"').firstMatch(h)?.group(1) ?? '';
        if (h.contains('filename=')) {
          final mime = RegExp(r'content-type: *([\w/.+-]+)', caseSensitive: false).firstMatch(h)?.group(1) ?? 'image/jpeg';
          final video = mime.startsWith('video/');
          var w = 540, hh = 674;
          if (!video) {
            try {
              final img = await decodeImageFromList(bytes);
              (w, hh) = (img.width, img.height);
              img.dispose();
            } catch (_) {
              throw _Err(415, "That file isn't a photo or video we can open");
            }
          }
          final p = '/media/up/${_next()}.${video ? 'mp4' : 'jpg'}';
          _files[p] = Uint8List.fromList(bytes);
          files.add({'url': p, 'thumb': p, 'kind': video ? 'video' : 'photo', 'width': w, 'height': hh});
        } else {
          data[name] = utf8.decode(bytes, allowMalformed: true);
        }
      }
      at = end;
    }
    return (data, files);
  }

  static Future<void> _file(HttpRequest r) async {
    final p = r.uri.path, res = r.response;
    Uint8List? b = _files[p];
    final m = RegExp(r'^/media/demo/([a-z]+\.(jpg|mp4))$').firstMatch(p);
    if (m != null) {
      try {
        b = _files[p] = Uint8List.sublistView(await rootBundle.load('assets/demo/${m.group(1)}'));
      } catch (_) {}
    }
    if (b == null) {
      res.statusCode = 404;
      return await res.close();
    }
    res.headers.set('content-type', p.endsWith('.mp4') ? 'video/mp4' : 'image/jpeg');
    res.headers.set('accept-ranges', 'bytes');
    // Video players ask for pieces of the file ("bytes=1000-").
    final range = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(r.headers.value('range') ?? '');
    var from = 0, to = b.length - 1;
    if (range != null) {
      from = int.parse(range.group(1)!);
      if (range.group(2)!.isNotEmpty) to = min(to, int.parse(range.group(2)!));
      if (from > to) {
        res.statusCode = 416;
        res.headers.set('content-range', 'bytes */${b.length}');
        return await res.close();
      }
      res.statusCode = 206;
      res.headers.set('content-range', 'bytes $from-$to/${b.length}');
    }
    res.contentLength = to - from + 1;
    res.add(Uint8List.sublistView(b, from, to + 1));
    await res.close();
  }

  static Future<void> _socket(HttpRequest r) async {
    final w = await WebSocketTransformer.upgrade(r);
    var ok = false;
    w.listen((raw) {
      try {
        final e = jsonDecode('$raw') as Map;
        if (!ok) {
          if (e['type'] == 'auth' && e['token'] == token) {
            ok = true;
            _sockets.add(w);
            w.add('{"type":"ready"}');
          } else {
            w.close(4401);
          }
        } else if (e['type'] == 'ping') {
          w.add('{"type":"pong"}');
        }
      } catch (_) {}
    }, onDone: () => _sockets.remove(w), onError: (_) => _sockets.remove(w));
  }

  static J _get(List<J> list, int id, String what) => list.firstWhere((x) => x['id'] == id, orElse: () => throw _Err(404, '$what not found'));

  static Object? _route(String method, List<String> path, Map<String, String> q, J b, List<J> files) {
    int n(String s) => int.tryParse(s) ?? (throw _Err(404, 'Not found'));
    String text(String k) {
      final t = '${b[k] ?? ''}'.trim();
      return t.isEmpty ? throw _Err(422, 'Type something first') : t;
    }

    bool seen(J x) => !_blocked.contains(x['by']);
    J squad(String id) => _get(_squads, n(id), 'Squad');
    J plan(String id) => _get(_plans, n(id), 'Plan');
    J post(String id) => _get(_posts, n(id), 'Post');
    J changed(J p) {
      _planChanged(p);
      return _plan(p);
    }

    J message(J m) {
      final j = _message(m);
      _push({'type': 'message_updated', 'message': j});
      return j;
    }

    switch ([method, ...path]) {
      // You
      case ['GET', 'auth', 'me']:
        return _me();
      case ['GET', 'config']:
        return {
          'features': {'discover': true, 'fun': true, 'wrapped': true, 'live_location': true},
          'plus': {'active': true, 'until': null, 'billing_on': false, 'price_paise': 4900, 'days': 30},
        };
      case ['PATCH', 'users', 'me']:
        for (final k in ['name', 'username', 'bio', 'upi_id']) {
          if (b[k] != null) _users[me]![k] = '${b[k]}'.trim();
        }
        return _me();
      case ['POST', 'users', 'me', 'avatar']:
        _users[me]!['avatar'] = files.first['url'];
        return _me();
      case ['GET', 'users', 'me', 'export']:
        return {'profile': _me(), 'posts': [for (final p in _posts) if (p['by'] == me) _post(p)]};

      // People
      case ['GET', 'users', 'suggested']:
        return [for (final u in _users.keys) if (u != me && !_blocked.contains(u) && !_follows.contains((me, u))) _u(u)];
      case ['GET', 'users', 'search']:
        final s = (q['q'] ?? '').toLowerCase().replaceFirst('@', '');
        return [for (final u in _users.values) if (u['id'] != me && !_blocked.contains(u['id']) && '${u['username']} ${u['name']}'.toLowerCase().contains(s)) _u(u['id'] as int)];
      case ['GET', 'users', final id, 'posts']:
        return [for (final p in _posts) if (p['by'] == n(id)) _post(p)];
      case ['GET', 'users', final id, 'followers']:
        return [for (final f in _follows) if (f.$2 == n(id)) {..._u(f.$1)!, 'is_following': _follows.contains((me, f.$1))}];
      case ['GET', 'users', final id, 'following']:
        return [for (final f in _follows) if (f.$1 == n(id)) {..._u(f.$2)!, 'is_following': _follows.contains((me, f.$2))}];
      case ['GET', 'users', final name]:
        return _profile(_users.values.firstWhere((u) => u['username'] == name && !_blocked.contains(u['id']), orElse: () => throw _Err(404, 'User not found'))['id'] as int);
      case ['POST', 'users', final id, 'follow']:
        _follows.add((me, n(id)));
        return _profile(n(id));
      case ['DELETE', 'users', final id, 'follow']:
        _follows.remove((me, n(id)));
        return _profile(n(id));
      case ['POST', 'users', final id, 'block']:
        _blocked.add(n(id));
        return {'blocked': true};
      case ['DELETE', 'users', final id, 'block']:
        _blocked.remove(n(id));
        return {'blocked': false};
      case ['GET', 'blocks']:
        return [for (final u in _blocked) _u(u)];
      case ['POST', 'reports'] || ['POST', 'feedback'] || ['POST', 'client-errors']:
        return {'ok': true};

      // Posts
      case ['GET', 'feed']:
        final before = int.tryParse(q['before_id'] ?? '');
        return [for (final p in _posts) if (seen(p) && (p['by'] == me || _follows.contains((me, p['by']))) && (before == null || (p['id'] as int) < before)) _post(p)];
      case ['POST', 'posts']:
        if (files.isEmpty) throw _Err(422, 'Add a photo or video');
        final p = <String, dynamic>{'id': _next(), 'by': me, 'caption': '${b['caption'] ?? ''}'.trim(), 'created_at': _iso(DateTime.now()), 'likes': <int>{}, 'media': files};
        _posts.insert(0, p);
        _later(4000, () {
          (p['likes'] as Set).add(3);
          _note('like', 'Zoya liked your post', '${p['caption']}', {'screen': 'post', 'post_id': p['id']});
        });
        return _post(p);
      case ['GET', 'posts', final id]:
        return _post(post(id));
      case ['DELETE', 'posts', final id]:
        _posts.remove(post(id));
        return {'deleted': true};
      case ['POST', 'posts', final id, 'like']:
        (post(id)['likes'] as Set).add(me);
        return _post(post(id));
      case ['DELETE', 'posts', final id, 'like']:
        (post(id)['likes'] as Set).remove(me);
        return _post(post(id));
      case ['GET', 'posts', final id, 'comments']:
        return [for (final c in _comments) if (c['post_id'] == n(id) && seen(c)) _comment(c)];
      case ['POST', 'posts', final id, 'comments']:
        final c = <String, dynamic>{'id': _next(), 'post_id': post(id)['id'], 'by': me, 'text': text('text'), 'created_at': _iso(DateTime.now())};
        _comments.add(c);
        return _comment(c);
      case ['DELETE', 'comments', final id]:
        _comments.removeWhere((c) => c['id'] == n(id));
        return {'deleted': true};

      // Squads
      case ['GET', 'squads']:
        return [for (final s in _squads) _squad(s)]..sort((a, c) => '${(c['last_message'] as Map?)?['at'] ?? ''}'.compareTo('${(a['last_message'] as Map?)?['at'] ?? ''}'));
      case ['POST', 'squads']:
        final s = <String, dynamic>{
          'id': _next(), 'name': text('name'), 'emoji': '${b['emoji'] ?? '🔥'}', 'invite_code': _code(), 'color': 'blue', 'muted': false, 'roles': <int, String>{me: 'admin'},
        };
        _squads.add(s);
        // Two friends join, so the new squad isn't empty.
        for (final (i, u) in [2, 4].indexed) {
          _later(4000 + i * 3000, () {
            if (!_squads.contains(s)) return;
            (s['roles'] as Map)[u] = 'member';
            _note('squad_join', "${_users[u]!['name']} joined ${s['name']} ${s['emoji']}", '', {'screen': 'squad', 'squad_id': s['id']});
          });
        }
        return _squad(s);
      case ['POST', 'squads', 'join']:
        final s = _squads.where((s) => s['invite_code'] == text('code').toUpperCase()).firstOrNull;
        if (s == null) throw _Err(404, 'No squad with that code. Joining friends needs the real server, not the demo.');
        return _squad(s);
      case ['GET', 'squads', final id]:
        return _squad(squad(id));
      case ['PATCH', 'squads', final id]:
        for (final k in ['name', 'emoji', 'color', 'muted']) {
          if (b[k] != null) squad(id)[k] = b[k];
        }
        return _squad(squad(id));
      case ['POST', 'squads', final id, 'rotate-code']:
        squad(id)['invite_code'] = _code();
        return _squad(squad(id));
      case ['POST', 'squads', final id, 'leave']:
        final s = squad(id);
        _squads.remove(s);
        _plans.removeWhere((p) => p['squad_id'] == s['id']);
        return {'left': true};
      case ['DELETE', 'squads', final id, 'members', final u]:
        (squad(id)['roles'] as Map).remove(n(u));
        return _squad(squad(id));
      case ['POST', 'squads', final id, 'members', final u, 'admin']:
        (squad(id)['roles'] as Map)[n(u)] = 'admin';
        return _squad(squad(id));

      // Chat
      case ['GET', 'squads', final id, 'messages']:
        final before = int.tryParse(q['before_id'] ?? '');
        final all = _msgs.where((m) => m['squad_id'] == squad(id)['id'] && seen(m) && (before == null || (m['id'] as int) < before)).toList();
        return {
          'messages': [for (final m in all.skip(max(0, all.length - 40))) _message(m)], 'read_up_to': _reads[n(id)] ?? {},
          'pinned': [for (final m in all.reversed) if (m['pinned'] == true) _message(m)],
        };
      case ['POST', 'squads', final id, 'messages']:
        final m = _say(squad(id)['id'] as int, me, text('text'), reply: b['reply_to_id'] as int?);
        _answer(n(id), m);
        return _message(m);
      case ['POST', 'squads', final id, 'messages', 'photo']:
        if (files.isEmpty) throw _Err(422, 'Add a photo');
        final m = _say(squad(id)['id'] as int, me, '${b['text'] ?? ''}'.trim(), image: files.first['url'] as String);
        _answer(n(id), m);
        return _message(m);
      case ['POST', 'squads', final id, 'read']:
        (_reads[n(id)] ??= {})['$me'] = b['message_id'] as int;
        return {'ok': true};
      case ['POST', 'messages', final id, 'react']:
        final m = _get(_msgs, n(id), 'Message'), all = m['reactions'] as Map;
        final l = (all['${b['emoji']}'] ??= <dynamic>[]) as List;
        l.contains(me) ? l.remove(me) : l.add(me);
        if (l.isEmpty) all.remove('${b['emoji']}');
        return message(m);
      case ['POST', 'messages', final id, 'pin']:
        final m = _get(_msgs, n(id), 'Message');
        m['pinned'] = m['pinned'] != true;
        return message(m);
      case ['DELETE', 'messages', final id]:
        final m = _get(_msgs, n(id), 'Message');
        m['text'] = 'This message was unsent';
        m['image'] = null;
        return message(m);

      // Plans
      case ['GET', 'squads', final id, 'plans']:
        final l = [for (final p in _plans) if (p['squad_id'] == n(id)) p];
        final recent = _ago(hours: 6);
        int rank(J p) => p['starts_at'] == null ? 1 : '${p['starts_at']}'.compareTo(recent) >= 0 ? 0 : 2;
        l.sort((a, c) => rank(a) != rank(c) ? rank(a) - rank(c) : '${a['starts_at']}'.compareTo('${c['starts_at']}') * (rank(a) == 2 ? -1 : 1));
        return [for (final p in l) _plan(p)];
      case ['GET', 'plans', 'upcoming']:
        final now = _iso(DateTime.now());
        final l = [for (final p in _plans) if (p['starts_at'] == null || '${p['starts_at']}'.compareTo(now) >= 0) p]
          ..sort((a, c) => '${a['starts_at'] ?? '9'}'.compareTo('${c['starts_at'] ?? '9'}'));
        return [for (final p in l) _plan(p)];
      case ['POST', 'squads', final id, 'plans']:
        final p = <String, dynamic>{
          'id': _next(), 'squad_id': squad(id)['id'], 'title': text('title'), 'description': '${b['description'] ?? ''}', 'location': '${b['location'] ?? ''}',
          'starts_at': b['starts_at'], 'created_by': me, 'created_at': _iso(DateTime.now()), 'repeat_weekly': b['repeat_weekly'] == true,
          'question': '${b['poll_question'] ?? ''}', 'closes_at': b['poll_closes_at'], 'rsvp': <int, String>{me: 'in'},
          'options': [for (final o in {...(b['options'] as List? ?? [])}) <String, dynamic>{'id': _next(), 'label': '$o', 'voters': <int>[]}],
          'items': [for (final i in (b['checklist'] as List? ?? [])) <String, dynamic>{'id': _next(), 'text': '$i', 'by': null, 'done': false}],
        };
        _plans.add(p);
        _react(p);
        return _plan(p);
      case ['GET', 'plans', final id]:
        return _plan(plan(id));
      case ['PATCH', 'plans', final id]:
        final p = plan(id);
        for (final k in ['title', 'description', 'location', 'starts_at']) {
          if (b[k] != null) p[k] = b[k];
        }
        if (b['clear_starts_at'] == true) p['starts_at'] = null;
        if (b['stop_repeating'] == true) p['repeat_weekly'] = false;
        return changed(p);
      case ['DELETE', 'plans', final id]:
        _plans.remove(plan(id));
        return {'deleted': true};
      case ['PUT', 'plans', final id, 'rsvp']:
        (plan(id)['rsvp'] as Map)[me] = '${b['status']}';
        return changed(plan(id));
      case ['POST', 'plans', final id, 'options']:
        (plan(id)['options'] as List).add(<String, dynamic>{'id': _next(), 'label': text('label'), 'voters': <int>[]});
        return changed(plan(id));
      case ['POST', 'plans', final id, 'options', final o, 'vote']:
        final v = _get((plan(id)['options'] as List).cast<J>(), n(o), 'Option')['voters'] as List;
        v.contains(me) ? v.remove(me) : v.add(me);
        return changed(plan(id));
      case ['POST', 'plans', final id, 'checklist']:
        (plan(id)['items'] as List).add(<String, dynamic>{'id': _next(), 'text': text('text'), 'by': null, 'done': false});
        return changed(plan(id));
      case ['PATCH', 'checklist', final id]:
        for (final p in _plans) {
          for (final i in (p['items'] as List).cast<J>()) {
            if (i['id'] != n(id)) continue;
            if (b['claim'] == true) i['by'] = me;
            if (b['claim'] == false && i['by'] == me) i['by'] = null;
            if (b['done'] != null) i['done'] = b['done'];
            return changed(p);
          }
        }
        throw _Err(404, 'Item not found');
      case ['POST', 'plans', final id, 'nudge']:
        final p = plan(id);
        final lazy = [for (final u in _friends(p['squad_id'] as int)) if (!(p['rsvp'] as Map).containsKey(u)) u];
        for (final (i, u) in lazy.indexed) {
          _later(2500 + i * 1500, () {
            (p['rsvp'] as Map)[u] = 'in';
            _planChanged(p);
          });
        }
        return {'nudged': lazy.length};
      case ['GET', 'plans', final id, 'locations']:
        final at = DateTime.tryParse('${plan(id)['starts_at']}');
        final diff = at?.difference(DateTime.now());
        final open = diff != null && diff.inMinutes <= 120 && diff.inHours >= -12;
        return {
          'open': open,
          'people': [if (open) for (final s in _spots) if (s['plan_id'] == n(id)) {'user': _u(s['user'] as int), 'lat': s['lat'], 'lon': s['lon'], 'updated_at': s['user'] == me ? s['updated_at'] : _ago(min: 1)}],
        };
      case ['PUT', 'plans', final id, 'location']:
        _spots.removeWhere((s) => s['user'] == me);
        _spots.add({'plan_id': plan(id)['id'], 'user': me, 'lat': b['lat'], 'lon': b['lon'], 'updated_at': _iso(DateTime.now())});
        _push({'type': 'location_updated', 'plan_id': n(id)});
        return {'sharing': true};
      case ['DELETE', 'plans', final id, 'location']:
        _spots.removeWhere((s) => s['user'] == me);
        _push({'type': 'location_updated', 'plan_id': n(id)});
        return {'sharing': false};

      // Photos
      case ['GET', 'plans', final id, 'media']:
        return [for (final m in _media) if (m['plan_id'] == plan(id)['id']) _photo(m)];
      case ['POST', 'plans', final id, 'media']:
        final added = [for (final f in files) <String, dynamic>{...f, 'id': _next(), 'plan_id': plan(id)['id'], 'by': me, 'created_at': _iso(DateTime.now())}];
        _media.insertAll(0, added.reversed);
        _push({'type': 'dump_updated', 'plan_id': n(id)});
        return [for (final m in added) _photo(m)];
      case ['DELETE', 'media', final id]:
        _media.removeWhere((m) => m['id'] == n(id));
        return {'deleted': true};
      case ['GET', 'memories']:
        final p = _plans.where((p) => p['id'] == 6).firstOrNull;
        return [
          if (p != null) {'plan_id': 6, 'title': p['title'], 'years': 1, 'squad': '🏖️ Goa Gang', 'pictures': [for (final m in _media) if (m['plan_id'] == 6) m['thumb']]},
        ];

      // Money
      case ['GET', 'squads', final id, 'expenses']:
        final p = int.tryParse(q['plan_id'] ?? '');
        return [for (final e in _expenses) if (e['squad_id'] == n(id) && (p == null || e['plan_id'] == p)) _expense(e)];
      case ['GET', 'squads', final id, 'balances']:
        return _balances(squad(id)['id'] as int);
      case ['POST', 'squads', final id, 'expenses']:
        final total = b['amount_paise'] as int, people = (b['participants'] as List).cast<int>();
        final v = {for (final e in (b['values'] as Map? ?? {}).entries) int.parse('${e.key}'): e.value as num};
        final given = [for (final u in people) v[u] ?? 0].fold<num>(0, (a, c) => a + c);
        if (total <= 0 || people.isEmpty) throw _Err(422, 'Add an amount and who shares it');
        if (b['split'] == 'exact' && given.round() != total) throw _Err(422, 'Exact amounts add up to ₹${(given / 100).toStringAsFixed(2)}, not ₹${(total / 100).toStringAsFixed(2)}');
        if (b['split'] == 'percent' && (given - 100).abs() > .01) throw _Err(422, 'Percentages must add up to 100');
        final e = <String, dynamic>{
          'id': _next(), 'squad_id': squad(id)['id'], 'description': text('description'), 'amount_paise': total, 'by': b['paid_by'], 'plan_id': b['plan_id'],
          'created_at': _iso(DateTime.now()), 'shares': _split(total, {for (final u in people) u: b['split'] == 'equal' || b['split'] == null ? 1 : v[u] ?? 0})..removeWhere((_, a) => a == 0),
        };
        _expenses.insert(0, e);
        _push({'type': 'money_updated', 'squad_id': n(id)});
        return _expense(e);
      case ['DELETE', 'expenses', final id]:
        final e = _get(_expenses, n(id), 'Expense');
        _expenses.remove(e);
        _push({'type': 'money_updated', 'squad_id': e['squad_id']});
        return {'deleted': true};
      case ['POST', 'squads', final id, 'settlements']:
        _settled.add({'squad_id': squad(id)['id'], 'from': b['from_user_id'] ?? me, 'to': b['to_user_id'], 'amount': b['amount_paise']});
        _push({'type': 'money_updated', 'squad_id': n(id)});
        return _balances(n(id));

      // Fun
      case ['GET', 'squads', final id, 'fun']:
        return _fun(squad(id)['id'] as int);
      case ['GET', 'squads', final id, 'wrapped']:
        return _wrapped(squad(id)['id'] as int, int.tryParse(q['year'] ?? '') ?? DateTime.now().year);
      case ['GET', 'squads', final id, 'fun-polls']:
        return [for (final p in _polls) if (p['squad_id'] == squad(id)['id']) _poll(p)];
      case ['POST', 'squads', final id, 'fun-polls']:
        final p = <String, dynamic>{'id': _next(), 'squad_id': squad(id)['id'], 'question': text('question'), 'by': me, 'created_at': _iso(DateTime.now()), 'votes': <int, int>{}};
        _polls.insert(0, p);
        for (final (i, u) in _friends(n(id)).indexed) {
          _later(2500 + i * 1500, () {
            final who = (squad(id)['roles'] as Map).keys.toList();
            (p['votes'] as Map)[u] = who[_rnd.nextInt(who.length)] as int;
            _push({'type': 'fun_updated', 'squad_id': n(id)});
          });
        }
        return _poll(p);
      case ['POST', 'fun-polls', final id, 'vote']:
        final p = _get(_polls, n(id), 'Poll');
        (p['votes'] as Map)[me] = b['user_id'] as int;
        return _poll(p);
      case ['DELETE', 'fun-polls', final id]:
        _polls.removeWhere((p) => p['id'] == n(id));
        return {'deleted': true};

      // Notifications
      case ['GET', 'notifications']:
        return _notes;
      case ['GET', 'notifications', 'unread-count']:
        return {'count': _notes.where((x) => x['read'] != true).length};
      case ['POST', 'notifications', 'read-all']:
        for (final x in _notes) {
          x['read'] = true;
        }
        return {'ok': true};
      case ['PUT', 'notifications', 'prefs']:
        _muted = [...(b['muted'] as List? ?? [])];
        return {'muted': _muted};
      case ['GET', 'discover', 'deals']:
        return [];
      default:
        throw _Err(503, 'This part needs the real LinkUp server, so it is off in the demo');
    }
  }

  static String _code() => List.generate(6, (_) => 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'[_rnd.nextInt(32)]).join();
}
