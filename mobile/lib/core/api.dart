// Talks to the LinkUp backend (the "client" in client-server).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  @override
  String toString() => message;
}

class Api {
  /// Where the backend lives.
  /// - Android emulator: 10.0.2.2 means "my PC's localhost".
  /// - Web / Windows / Mac / iOS simulator: localhost.
  /// - Real phone on your Wi-Fi: flutter run --dart-define=API_URL=http://<PC IP>:8000
  /// Server address typed on the login screen (saved on the phone). Wins over everything.
  static String? serverOverride;

  static String get base {
    final o = serverOverride?.trim();
    if (o != null && o.isNotEmpty) return o.endsWith('/') ? o.substring(0, o.length - 1) : o;
    const fromBuild = String.fromEnvironment('API_URL');
    if (fromBuild.isNotEmpty) return fromBuild;
    // Web version opened from the real server (e.g. http://1.2.3.4/app/) → same server.
    if (kIsWeb && !{'localhost', '127.0.0.1'}.contains(Uri.base.host)) return Uri.base.origin;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) return 'http://10.0.2.2:8000';
    return 'http://localhost:8000';
  }

  static String? token;

  /// Called when the server says the login expired (401). Session sets this.
  static VoidCallback? onUnauthorized;

  static Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  static Uri uri(String path, [Map<String, dynamic>? q]) {
    final u = Uri.parse('$base$path');
    if (q == null) return u;
    return u.replace(queryParameters: {
      for (final e in q.entries)
        if (e.value != null) e.key: '${e.value}'
    });
  }

  /// Full URL for a "/media/..." path from the server.
  static String media(String? path) {
    if (path == null || path.isEmpty) return '';
    return path.startsWith('http') ? path : '$base$path';
  }

  static String get wsUrl => '${base.replaceFirst('http', 'ws')}/ws';

  static dynamic _decode(http.Response res) {
    dynamic body;
    try {
      body = res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      body = null;
    }
    if (res.statusCode == 401 && token != null) onUnauthorized?.call();
    if (res.statusCode >= 400) {
      var msg = 'Something went wrong (${res.statusCode})';
      final detail = body is Map ? body['detail'] : null;
      if (detail is String) msg = detail;
      if (detail is List && detail.isNotEmpty && detail.first is Map) {
        // FastAPI validation errors: [{"loc": [...], "msg": "..."}]
        final first = detail.first as Map;
        final field = (first['loc'] as List?)?.last;
        msg = '${field != null ? '$field: ' : ''}${first['msg']}';
      }
      throw ApiException(res.statusCode, msg);
    }
    return body;
  }

  static Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call().timeout(const Duration(seconds: 30));
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException(0, "Can't reach LinkUp — check your internet (server: $base)");
    }
  }

  /// True while the app is showing saved copies because the server can't be reached.
  static final offline = ValueNotifier<bool>(false);

  static final _keep = RegExp(r'^/(feed|squads|config|plans/upcoming|plans/\d+(/media)?|squads/\d+(/(plans|messages|balances|expenses|fun|fun-polls))?)$');

  static Future<dynamic> get(String path, [Map<String, dynamic>? q]) async {
    final keep = (q == null || q.values.every((v) => v == null)) && _keep.hasMatch(path);
    final asked = token;
    try {
      final r = await _guard(() async => _decode(await http.get(uri(path, q), headers: _headers)));
      offline.value = false;
      if (keep && token == asked && token != null) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('c:$path', jsonEncode(r)).catchError((_) => false); // storage full: just skip
      }
      return r;
    } on ApiException catch (e) {
      if (e.status != 0 || !keep) rethrow;
      final saved = (await SharedPreferences.getInstance()).getString('c:$path');
      if (saved == null) rethrow;
      offline.value = true;
      return jsonDecode(saved);
    }
  }

  /// Download a file (e.g. an expense report).
  static Future<Uint8List> download(String path) => _guard(() async {
        final res = await http.get(uri(path), headers: _headers);
        if (res.statusCode >= 400) _decode(res); // throws the server's message
        return res.bodyBytes;
      });

  static Future<dynamic> post(String path, [Object? body]) =>
      _guard(() async => _decode(await http.post(uri(path), headers: _headers, body: jsonEncode(body ?? {}))));

  static Future<dynamic> put(String path, [Object? body]) =>
      _guard(() async => _decode(await http.put(uri(path), headers: _headers, body: jsonEncode(body ?? {}))));

  static Future<dynamic> patch(String path, [Object? body]) =>
      _guard(() async => _decode(await http.patch(uri(path), headers: _headers, body: jsonEncode(body ?? {}))));

  static Future<dynamic> delete(String path) =>
      _guard(() async => _decode(await http.delete(uri(path), headers: _headers)));

  /// Upload photos/videos as multipart/form-data (works on phone, desktop and web).
  static Future<dynamic> upload(String path, List<XFile> files,
      {String field = 'files', Map<String, String> fields = const {}}) {
    return _guard(() async {
      final req = http.MultipartRequest('POST', uri(path));
      if (token != null) req.headers['Authorization'] = 'Bearer $token';
      req.fields.addAll(fields);
      for (final f in files) {
        req.files.add(http.MultipartFile.fromBytes(field, await f.readAsBytes(),
            filename: f.name, contentType: MediaType.parse(f.mimeType ?? guessMime(f.name))));
      }
      final streamed = await req.send().timeout(const Duration(minutes: 5));
      return _decode(await http.Response.fromStream(streamed));
    });
  }

  static String guessMime(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.gif')) return 'image/gif';
    if (n.endsWith('.mp4')) return 'video/mp4';
    if (n.endsWith('.mov')) return 'video/quicktime';
    if (n.endsWith('.webm')) return 'video/webm';
    return 'image/jpeg';
  }
}
