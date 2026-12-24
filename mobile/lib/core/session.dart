import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'demo.dart';
import 'live.dart';
import 'live_share.dart';
import 'vault.dart';

/// Who is logged in. Screens listen to [Session.me] and rebuild when it changes.
class Session {
  static final me = ValueNotifier<Map<String, dynamic>?>(null);
  static final navigatorKey = GlobalKey<NavigatorState>();
  static VoidCallback? onLoggedOut;

  /// Feature switches and LinkUp+ status from the server.
  static final config = ValueNotifier<Map<String, dynamic>>({});

  /// Unknown = on, so an old server or a slow answer never hides things.
  static bool feature(String name) => (config.value['features'] as Map?)?[name] != false;

  /// People you blocked or who blocked you.
  static Set<int> get hidden => ((me.value?['hidden_ids'] as List?) ?? const []).cast<int>().toSet();

  static Future<void> refreshConfig() async {
    try {
      config.value = Map<String, dynamic>.from(await Api.get('/config') as Map);
    } catch (_) {}
  }

  static int get myId => (me.value?['id'] as int?) ?? 0;

  /// On app start: reuse the saved token. Works offline too (uses the cached profile).
  static Future<bool> restore() async {
    Api.onUnauthorized = () => logout();
    final prefs = await SharedPreferences.getInstance();
    Api.serverOverride = prefs.getString('server');
    if (prefs.getBool('demo') == true) {
      try {
        await startDemo();
        return true;
      } catch (_) {
        await logout(silent: true);
        return false;
      }
    }
    final token = await Vault.readToken();
    if (token == null) return false;
    Api.token = token;
    final cached = prefs.getString('me');
    if (cached != null) me.value = Map<String, dynamic>.from(jsonDecode(cached));
    try {
      await refreshMe();
    } on ApiException catch (e) {
      if (e.status == 401) {
        await logout(silent: true);
        return false;
      }
      if (me.value == null) return false; // offline and nothing cached
    }
    Live.connect();
    refreshConfig();
    return true;
  }

  /// Save the server address from the login screen (e.g. http://192.168.1.7:8000).
  static Future<void> setServer(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    final v = url?.trim() ?? '';
    Api.serverOverride = v.isEmpty ? null : (v.startsWith('http') ? v : 'http://$v');
    if (Api.serverOverride == null) {
      await prefs.remove('server');
    } else {
      await prefs.setString('server', Api.serverOverride!);
    }
  }

  /// "Try the demo": sample friends on this phone only, no account or server needed.
  static Future<void> startDemo() async {
    await Demo.start();
    (await SharedPreferences.getInstance()).setBool('demo', true);
    Api.serverOverride = Demo.url; // not saved: the real server address stays as it was
    await loggedIn(Demo.login());
  }

  static Future<void> loggedIn(Map<String, dynamic> res) async {
    Api.token = res['token'] as String;
    final prefs = await SharedPreferences.getInstance();
    await Vault.saveToken(Api.token!);
    _setMe(Map<String, dynamic>.from(res['user'] as Map), prefs);
    Live.connect();
    refreshConfig();
  }

  static Future<void> refreshMe() async {
    final data = Map<String, dynamic>.from(await Api.get('/auth/me') as Map);
    _setMe(data, await SharedPreferences.getInstance());
  }

  static void _setMe(Map<String, dynamic> data, SharedPreferences prefs) {
    me.value = data;
    prefs.setString('me', jsonEncode(data));
  }

  static Future<void> logout({bool silent = false}) async {
    try {
      await LiveShare.stop();
    } catch (_) {}
    Live.disconnect();
    Api.token = null;
    me.value = null;
    final prefs = await SharedPreferences.getInstance();
    await Vault.clear();
    await prefs.remove('me');
    if (prefs.getBool('demo') == true) {
      await prefs.remove('demo');
      await Demo.stop();
      Api.serverOverride = prefs.getString('server');
    }
    // Saved copies for offline use belong to this account, so they go too.
    for (final k in prefs.getKeys().where((k) => k.startsWith('c:')).toList()) {
      await prefs.remove(k);
    }
    if (!silent) onLoggedOut?.call();
  }
}
