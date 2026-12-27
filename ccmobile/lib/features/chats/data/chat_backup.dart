import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/app_image_cache.dart';
import '../../../core/storage/local_db.dart';
import '../providers/voice_playback.dart';
import 'chat_archive.dart';

/// When the last cloud backup was made (users/{uid}/private/backup).
class BackupInfo {
  const BackupInfo({required this.at, required this.bytes, required this.messages, required this.media});
  final DateTime at;
  final int bytes;
  final int messages;
  final int media;
}

/// Cloud backup of the chats kept on this phone (ChitChat Business plans).
///
/// The kept messages ([ChatArchive], SQLite `keep:<chatId>`) go to
/// Storage backups/{uid}/chats.json.gz, with the photos and voice notes
/// that are on the phone under backups/{uid}/media/ (each uploaded once).
/// Only the account's own phone can read them (storage.rules). Restoring
/// on a new phone puts them back into the archive and the media caches,
/// so the chats are there again after signing in.
class ChatBackup {
  ChatBackup(this._local, this._db, this._storage, this._archive);
  final LocalDb _local;
  final FirebaseFirestore _db;
  final FirebaseStorage _storage;
  final ChatArchive _archive;

  static const _prefix = 'keep:';
  static String _uploaded(String uid) => 'backupMedia:$uid:';
  static String _safe(String path) => path.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  Reference _file(String uid) => _storage.ref('backups/$uid/chats.json.gz');
  Reference _media(String uid, String path) => _storage.ref('backups/$uid/media/${_safe(path)}');
  DocumentReference<Map<String, dynamic>> _info(String uid) => _db.doc('users/$uid/private/backup');

  Stream<BackupInfo?> watchInfo(String uid) => _info(uid).snapshots().map((d) {
        final m = d.data();
        final at = (m?['at'] as Timestamp?)?.toDate();
        if (m == null || at == null) return null;
        return BackupInfo(
          at: at,
          bytes: (m['bytes'] as num?)?.toInt() ?? 0,
          messages: (m['messages'] as num?)?.toInt() ?? 0,
          media: (m['media'] as num?)?.toInt() ?? 0,
        );
      });

  Future<BackupInfo?> info(String uid) async => watchInfo(uid).first;

  /// Back up now. [onProgress] 0..1.
  Future<BackupInfo> backUp(String uid, {void Function(double)? onProgress}) async {
    if (kIsWeb) throw StateError('Backups are made on the phone');
    // The source is the archive: make sure it is on and up to date.
    if (!_archive.enabled(uid)) await _archive.setEnabled(uid, true);
    await _archive.syncAll(uid, force: true);
    final rows = _local.listPrefix(uid, _prefix);
    final chats = <String, List<List<Object?>>>{};
    final media = <({String path, String kind})>[];
    for (final r in rows) {
      final chatId = r.coll.substring(_prefix.length);
      (chats[chatId] ??= []).add([r.id, r.sort, r.data]);
      final m = r.data['media'];
      final type = r.data['type'];
      if (m is Map && m['path'] is String && (type == 'image' || type == 'voice')) {
        media.add((path: m['path'] as String, kind: type as String));
      }
      if (m is Map && m['thumbPath'] is String && type == 'video') {
        media.add((path: m['thumbPath'] as String, kind: 'image'));
      }
    }
    // Photos and voice notes that are on the phone, each uploaded once.
    var done = 0;
    final kept = <String>[];
    for (final item in media) {
      done++;
      onProgress?.call(0.85 * done / (media.length + 1));
      final key = '${_uploaded(uid)}${item.path}';
      if (_local.kvGet(key) != null) {
        kept.add(item.path);
        continue;
      }
      final File? f = item.kind == 'voice'
          ? await VoicePlaybackController.keptVoiceNote(item.path)
          : (await appImageCache.getFileFromCache(item.path))?.file;
      if (f == null) continue;
      try {
        await _media(uid, item.path).putFile(f, SettableMetadata(contentType: item.kind == 'voice' ? 'audio/mp4' : 'image/jpeg'));
        _local.kvSet(key, '1');
        kept.add(item.path);
      } catch (e) {
        debugPrint('[backup] ${item.path}: $e');
      }
    }
    final payload = gzip.encode(utf8.encode(jsonEncode({
      'v': 1,
      'at': DateTime.now().millisecondsSinceEpoch,
      'chats': chats,
      'media': {for (final m in media) if (kept.contains(m.path)) m.path: m.kind},
    })));
    onProgress?.call(0.9);
    await _file(uid).putData(Uint8List.fromList(payload), SettableMetadata(contentType: 'application/gzip'));
    final info = BackupInfo(at: DateTime.now(), bytes: payload.length, messages: rows.length, media: kept.length);
    await _info(uid).set({
      'at': FieldValue.serverTimestamp(),
      'bytes': info.bytes,
      'messages': info.messages,
      'media': info.media,
    });
    onProgress?.call(1);
    return info;
  }

  /// Put the last backup back on this phone (after signing in on a new one).
  /// Returns how many messages came back.
  Future<int> restore(String uid, {void Function(double)? onProgress}) async {
    if (kIsWeb) return 0;
    final bytes = await _file(uid).getData(512 * 1024 * 1024);
    if (bytes == null) return 0;
    final json = jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
    final chats = (json['chats'] as Map?) ?? const {};
    if (!_archive.enabled(uid)) await _archive.setEnabled(uid, true);
    var count = 0;
    for (final e in chats.entries) {
      final rows = [
        for (final r in (e.value as List))
          if (r is List && r.length == 3 && r[2] is Map)
            (id: r[0] as String, sort: (r[1] as num).toInt(), data: Map<String, dynamic>.from(r[2] as Map)),
      ];
      _local.putAll(uid, ChatArchive.coll(e.key as String), rows);
      count += rows.length;
    }
    onProgress?.call(0.3);
    final media = ((json['media'] as Map?) ?? const {}).entries.toList();
    for (var i = 0; i < media.length; i++) {
      onProgress?.call(0.3 + 0.7 * (i + 1) / media.length);
      final path = media[i].key as String;
      final kind = media[i].value;
      try {
        final data = await _media(uid, path).getData(64 * 1024 * 1024);
        if (data == null) continue;
        if (kind == 'voice') {
          final f = await VoicePlaybackController.voiceNoteFile(path);
          await f.parent.create(recursive: true);
          await f.writeAsBytes(data, flush: true);
        } else {
          await appImageCache.putFile('backup://$path', data, key: path, fileExtension: 'jpg');
        }
        _local.kvSet('${_uploaded(uid)}$path', '1');
      } catch (e) {
        debugPrint('[restore] $path: $e');
      }
    }
    return count;
  }

  bool _auto = false;

  /// Daily: back up again when the last backup is a day old (plan holders;
  /// the caller checks the plan). Quietly does nothing on failure.
  Future<void> autoBackUp(String uid) async {
    if (_auto || kIsWeb) return;
    _auto = true;
    try {
      final last = await info(uid);
      if (last != null && DateTime.now().difference(last.at) < const Duration(hours: 24)) return;
      // Nothing kept here yet and a backup exists: that is a restore, not a backup.
      if (last != null && _archive.count(uid) == 0) return;
      await backUp(uid);
    } catch (e) {
      debugPrint('[backup] auto: $e');
    } finally {
      _auto = false;
    }
  }

  /// Delete the cloud copy (the phone's copy stays).
  Future<void> deleteBackup(String uid) async {
    try {
      await _file(uid).delete();
    } catch (_) {}
    try {
      final all = await _storage.ref('backups/$uid/media').listAll();
      for (final r in all.items) {
        await r.delete().catchError((_) {});
      }
    } catch (_) {}
    _local.kvClear(_uploaded(uid));
    await _info(uid).delete();
  }
}

final chatBackupProvider = Provider<ChatBackup>((ref) => ChatBackup(
      ref.watch(localDbProvider),
      ref.watch(firestoreProvider),
      ref.watch(storageProvider),
      ref.watch(chatArchiveProvider),
    ));

final backupInfoProvider = StreamProvider<BackupInfo?>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(null);
  return ref.watch(chatBackupProvider).watchInfo(uid);
});
