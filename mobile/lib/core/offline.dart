// Saves photo-dump albums on the phone so they open without internet.
// (On the web, browsers handle downloads themselves, so this is skipped there.)
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'api.dart';

class Offline {
  static bool get supported => !kIsWeb;

  static Future<Directory> _dir(int planId) async {
    final root = await getApplicationDocumentsDirectory();
    final d = Directory('${root.path}/LinkUp/album_$planId');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static String _name(Map<String, dynamic> m) {
    final url = (m['url'] as String?) ?? '';
    final ext = url.contains('.') ? url.substring(url.lastIndexOf('.')) : '.jpg';
    return '${m['id']}$ext';
  }

  /// Download every item. [onProgress] gets (done, total).
  static Future<int> saveAlbum(int planId, List<Map<String, dynamic>> items, void Function(int, int) onProgress) async {
    final dir = await _dir(planId);
    var done = 0;
    for (final m in items) {
      final f = File('${dir.path}/${_name(m)}');
      if (!await f.exists()) {
        final res = await http.get(Uri.parse(Api.media(m['url'] as String?)));
        if (res.statusCode == 200) await f.writeAsBytes(res.bodyBytes);
      }
      done++;
      onProgress(done, items.length);
    }
    return done;
  }

  /// Files saved for this album (newest first).
  static Future<List<File>> album(int planId) async {
    if (!supported) return [];
    final dir = await _dir(planId);
    final files = dir.listSync().whereType<File>().toList()
      ..sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static Future<bool> isSaved(int planId, Map<String, dynamic> m) async {
    if (!supported) return false;
    return File('${(await _dir(planId)).path}/${_name(m)}').exists();
  }

  static Future<void> saveOne(int planId, Map<String, dynamic> m) => saveAlbum(planId, [m], (_, __) {});
}
