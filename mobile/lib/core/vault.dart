import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the login token encrypted by the phone (Android Keystore / iPhone Keychain /
/// Windows Credential store). Browsers have no such place, so the web version uses
/// ordinary browser storage.
class Vault {
  static const _box = FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  static Future<String?> readToken() async {
    final prefs = await SharedPreferences.getInstance();
    final plain = prefs.getString('token');
    if (kIsWeb) return plain;
    try {
      if (plain != null) {
        // From an older version: move it to the encrypted place.
        await _box.write(key: 'token', value: plain);
        await prefs.remove('token');
        return plain;
      }
      return await _box.read(key: 'token');
    } catch (_) {
      return plain; // no secure storage on this device: worst case, log in again
    }
  }

  static Future<void> saveToken(String token) async {
    if (!kIsWeb) {
      try {
        await _box.write(key: 'token', value: token);
        return;
      } catch (_) {}
    }
    await (await SharedPreferences.getInstance()).setString('token', token);
  }

  static Future<void> clear() async {
    await (await SharedPreferences.getInstance()).remove('token');
    if (kIsWeb) return;
    try {
      await _box.delete(key: 'token');
    } catch (_) {}
  }
}
