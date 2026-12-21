import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'live.dart';

/// Who is logged in. Screens listen to [Session.me] and rebuild when it changes.
class Session {
  static final me = ValueNotifier<Map<String, dynamic>?>(null);
  static final navigatorKey = GlobalKey<NavigatorState>();
  static VoidCallback? onLoggedOut;

  static int get myId => (me.value?['id'] as int?) ?? 0;

  /// On app start: reuse the saved token. Works offline too (uses the cached profile).
  static Future<bool> restore() async {
    Api.onUnauthorized = () => logout();
    final prefs = await SharedPreferences.getInstance();
    Api.serverOverride = prefs.getString('server');
    final token = prefs.getString('token');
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

  static Future<void> loggedIn(Map<String, dynamic> res) async {
    Api.token = res['token'] as String;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('token', Api.token!);
    _setMe(Map<String, dynamic>.from(res['user'] as Map), prefs);
    Live.connect();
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
    Live.disconnect();
    Api.token = null;
    me.value = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
    await prefs.remove('me');
    if (!silent) onLoggedOut?.call();
  }
}
