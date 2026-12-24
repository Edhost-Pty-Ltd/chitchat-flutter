import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Reads values the React Native app left in AsyncStorage
/// (@react-native-async-storage 2.2, legacy storage) when this app is
/// installed over it with the same bundle id / application id.
///
///   iOS:     `Library/Application Support/<bundle id>/RCTAsyncLocalStorage_V1/`
///            manifest.json (values over 1 KB live in a file named md5(key))
///   Android: databases/RKStorage, table catalystLocalStorage(key, value)
///
/// Read-only; nothing is changed or deleted. Any failure returns null.
abstract final class LegacyRnStorage {
  static Future<String?> read(String key) async {
    try {
      if (Platform.isIOS) return await _readIos(key);
      if (Platform.isAndroid) return await _readAndroid(key);
    } catch (_) {
      // No React Native data on this phone, or an unexpected format.
    }
    return null;
  }

  static Future<String?> _readIos(String key) async {
    final bundleId = (await PackageInfo.fromPlatform()).packageName;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/$bundleId/RCTAsyncLocalStorage_V1');
    final manifest = File('${dir.path}/manifest.json');
    if (!await manifest.exists()) return null;
    final map = jsonDecode(await manifest.readAsString());
    if (map is! Map || !map.containsKey(key)) return null;
    final inline = map[key];
    if (inline is String) return inline;
    final file = File('${dir.path}/${md5.convert(utf8.encode(key))}');
    return await file.exists() ? await file.readAsString() : null;
  }

  static Future<String?> _readAndroid(String key) async {
    // getApplicationSupportDirectory() is <data dir>/files on Android.
    final dataDir = (await getApplicationSupportDirectory()).parent.path;
    final path = '$dataDir/databases/RKStorage';
    if (!await File(path).exists()) return null;
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      final rows = db.select('SELECT value FROM catalystLocalStorage WHERE key = ? LIMIT 1', [key]);
      return rows.isEmpty ? null : rows.first['value'] as String?;
    } finally {
      db.close();
    }
  }

  /// RN services/knownNumbers.ts `known_numbers_v1`: [{phoneNumber, app, lastAt}],
  /// returned newest first.
  static Future<List<String>> knownNumbers() async {
    final raw = await read('known_numbers_v1');
    if (raw == null) return const [];
    try {
      final list = (jsonDecode(raw) as List).whereType<Map>().where((n) => n['phoneNumber'] is String).toList()
        ..sort((a, b) => ((b['lastAt'] as num?) ?? 0).compareTo((a['lastAt'] as num?) ?? 0));
      return [for (final n in list) n['phoneNumber'] as String];
    } catch (_) {
      return const [];
    }
  }
}
