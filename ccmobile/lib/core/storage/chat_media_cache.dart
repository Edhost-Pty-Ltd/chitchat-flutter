import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../data_saver/usage_meter.dart';

/// Chat videos kept on the phone (WhatsApp style): downloaded the first time
/// they are opened, then played from the file every time after, also after
/// the app is closed or the phone restarts. Videos I send are copied in when
/// they upload, so I never download my own.
///
/// Files live in Application Support (not the temporary/cache folder, which
/// the system may empty). The folder is kept under [maxBytes]: the videos
/// opened longest ago go first. Settings > Storage > Clear empties it.
class ChatMediaCache {
  ChatMediaCache._();
  static final instance = ChatMediaCache._();

  static const maxBytes = 2 * 1024 * 1024 * 1024; // 2 GB

  final _inFlight = <String, Future<File?>>{};
  final _progress = <String, ValueNotifier<double>>{};
  Future<Directory>? _dir;

  Future<Directory> _folder() => _dir ??= () async {
        final base = await getApplicationSupportDirectory();
        final dir = Directory('${base.path}/chat_media');
        await dir.create(recursive: true);
        // Not into iCloud / device backups: it can always be downloaded again.
        return dir;
      }();

  Future<File> _fileFor(String path) async =>
      File('${(await _folder()).path}/${path.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_')}');

  /// The file, if it is on the phone already (opening it marks it as used).
  Future<File?> cached(String path) async {
    if (kIsWeb) return null;
    final f = await _fileFor(path);
    if (!await f.exists()) return null;
    unawaited(f.setLastModified(DateTime.now()).catchError((_) {}));
    return f;
  }

  /// 0..1 while [path] downloads; null when nothing is downloading.
  ValueListenable<double>? progress(String path) => _progress[path];

  /// Download once; callers asking for the same file share the download.
  /// [url] gives the download URL (asked only when the file is not here).
  Future<File?> fetch(String path, Future<String> Function() url) {
    if (kIsWeb) return Future.value(null);
    return _inFlight[path] ??= _download(path, url).whenComplete(() {
      _inFlight.remove(path);
      _progress.remove(path)?.dispose();
    });
  }

  /// A video I sent: keep my copy so I never download it.
  Future<void> seed(String path, File local) async {
    if (kIsWeb) return;
    try {
      final f = await _fileFor(path);
      if (!await f.exists()) await local.copy(f.path);
      unawaited(_trim());
    } catch (e) {
      debugPrint('[chatMedia] seed $path failed: $e');
    }
  }

  /// Everything downloaded (Settings > Storage).
  Future<void> clear() async {
    if (kIsWeb) return;
    try {
      final dir = await _folder();
      await for (final e in dir.list()) {
        try {
          await e.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  static String _prefix(String chatId) => 'chats_${chatId}_media_';

  /// Bytes of kept videos and files per chat (usage screen).
  Future<Map<String, int>> sizeByChat() async {
    final out = <String, int>{};
    if (kIsWeb) return out;
    try {
      await for (final e in (await _folder()).list()) {
        if (e is! File || e.path.endsWith('.part')) continue;
        final name = e.uri.pathSegments.last;
        if (!name.startsWith('chats_')) continue;
        final i = name.lastIndexOf('_media_');
        if (i <= 6) continue;
        final chatId = name.substring(6, i);
        out[chatId] = (out[chatId] ?? 0) + await e.length();
      }
    } catch (_) {}
    return out;
  }

  /// Remove what was kept from one chat. Returns the bytes freed.
  Future<int> clearChat(String chatId) async {
    var freed = 0;
    if (kIsWeb) return freed;
    try {
      final prefix = _prefix(chatId);
      await for (final e in (await _folder()).list()) {
        if (e is File && e.uri.pathSegments.last.startsWith(prefix)) {
          final n = await e.length();
          await e.delete();
          freed += n;
        }
      }
    } catch (_) {}
    return freed;
  }

  /// Total bytes kept.
  Future<int> totalBytes() async {
    var total = 0;
    if (kIsWeb) return total;
    try {
      await for (final e in (await _folder()).list()) {
        if (e is File) total += await e.length();
      }
    } catch (_) {}
    return total;
  }

  Future<File?> _download(String path, Future<String> Function() url) async {
    final file = await _fileFor(path);
    if (await file.exists()) return file;
    final partial = File('${file.path}.part');
    final notifier = _progress[path] = ValueNotifier<double>(0);
    final client = HttpClient();
    try {
      final req = await client.getUrl(Uri.parse(await url()));
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final total = res.contentLength;
      var got = 0;
      final sink = partial.openWrite();
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) notifier.value = got / total;
      }
      await sink.close();
      final done = await partial.rename(file.path);
      UsageMeter.instance.recordReceived(UsageKind.video, got, chatId: chatIdOfStoragePath(path));
      unawaited(_trim());
      return done;
    } catch (e) {
      debugPrint('[chatMedia] download $path failed: $e');
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
      return null;
    } finally {
      client.close();
    }
  }

  /// Keep the folder under [maxBytes]: drop the least recently opened.
  Future<void> _trim() async {
    try {
      final dir = await _folder();
      final files = <File>[];
      var total = 0;
      await for (final e in dir.list()) {
        if (e is File && !e.path.endsWith('.part')) {
          files.add(e);
          total += await e.length();
        }
      }
      if (total <= maxBytes) return;
      final dated = [for (final f in files) (f, await f.lastModified())]..sort((a, b) => a.$2.compareTo(b.$2));
      for (final (f, _) in dated) {
        if (total <= maxBytes) break;
        final size = await f.length();
        await f.delete();
        total -= size;
      }
    } catch (_) {}
  }
}
