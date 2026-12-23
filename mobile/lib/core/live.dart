import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

/// One WebSocket to the server, kept open while the app runs.
/// Screens listen to [Live.events] for new messages, typing dots, plan changes…
class Live {
  static WebSocketChannel? _ch;
  static StreamSubscription? _sub;
  static Timer? _ping, _retry;
  static int _attempt = 0;
  static final _events = StreamController<Map<String, dynamic>>.broadcast();
  static Stream<Map<String, dynamic>> get events => _events.stream;

  /// Unread notification count for the bell badge.
  static final unread = ValueNotifier<int>(0);
  static final connected = ValueNotifier<bool>(false);

  static void connect() {
    if (Api.token == null) return;
    _close();
    try {
      _ch = WebSocketChannel.connect(Uri.parse(Api.wsUrl));
    } catch (_) {
      _scheduleRetry();
      return;
    }
    // The token goes in the first message, not in the address (addresses get logged).
    send({'type': 'auth', 'token': Api.token});
    _sub = _ch!.stream.listen((raw) {
      try {
        final e = Map<String, dynamic>.from(jsonDecode(raw as String));
        if (e['type'] == 'ready') {
          _attempt = 0;
          connected.value = true;
          return;
        }
        if (e['type'] == 'notification') unread.value = unread.value + 1;
        _events.add(e);
      } catch (_) {}
    }, onDone: _scheduleRetry, onError: (_) => _scheduleRetry(), cancelOnError: true);
    // Phones and routers drop idle connections, so say hi every 25 s.
    _ping = Timer.periodic(const Duration(seconds: 25), (_) => send({'type': 'ping'}));
    refreshUnread();
  }

  static Future<void> refreshUnread() async {
    try {
      unread.value = (await Api.get('/notifications/unread-count'))['count'] as int;
    } catch (_) {}
  }

  static void send(Map<String, dynamic> event) {
    try {
      _ch?.sink.add(jsonEncode(event));
    } catch (_) {}
  }

  static DateTime _lastTyping = DateTime(2000);

  /// Tell the squad "I'm typing" — at most once every 3 seconds.
  static void typing(int squadId) {
    final now = DateTime.now();
    if (now.difference(_lastTyping).inSeconds < 3) return;
    _lastTyping = now;
    send({'type': 'typing', 'squad_id': squadId});
  }

  /// Reconnect with growing waits: 1s, 2s, 4s… up to 30s ("exponential backoff").
  static void _scheduleRetry() {
    connected.value = false;
    _ping?.cancel();
    if (Api.token == null) return;
    _retry?.cancel();
    final secs = [1, 2, 4, 8, 16, 30][_attempt.clamp(0, 5)];
    _attempt++;
    _retry = Timer(Duration(seconds: secs), connect);
  }

  static void _close() {
    _ping?.cancel();
    _retry?.cancel();
    _sub?.cancel();
    try {
      _ch?.sink.close();
    } catch (_) {}
    _ch = null;
  }

  static void disconnect() {
    _close();
    connected.value = false;
    unread.value = 0;
  }
}
