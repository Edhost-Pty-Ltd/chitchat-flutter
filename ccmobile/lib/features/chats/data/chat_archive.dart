import 'dart:async';
import 'dart:collection';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data_saver/data_saver.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/app_image_cache.dart';
import '../../../core/storage/local_db.dart';
import '../../../core/storage/media_service.dart';
import '../domain/chat_models.dart';
import '../providers/voice_playback.dart';

/// "Keep chats on this phone".
///
/// Messages are deleted from the server 72 hours after they are sent
/// (functions cleanupExpiredMessages). With this on, every message this
/// phone receives is also written to its SQLite database (collection
/// `keep:<chatId>`, scoped to the signed-in account) and stays there, with
/// the photos and voice notes downloaded, so the chat history stays on the
/// phone. Nothing is uploaded anywhere.
///
/// Disappearing messages are never kept: a message with an `expiresAt`, or any
/// message of a chat whose timer is on, is not written here (and one saved
/// before the server stamped it is removed again).
///
/// Signing out deletes it (SessionActions clears the account's rows), so
/// signing in again starts empty. It is per phone and per account.
class ChatArchive {
  ChatArchive(this._local, this._db, this._media);
  final LocalDb _local;
  final FirebaseFirestore _db;
  final MediaService _media;

  static String coll(String chatId) => 'keep:$chatId';
  static const _prefix = 'keep:';
  static String _flag(String uid) => 'keepChats:$uid';
  static String _since(String uid, String chatId) => 'keepSince:$uid:$chatId';
  static String _syncedAt(String uid) => 'keepSyncedAt:$uid';

  /// How often the background pass looks for messages in chats not opened.
  static const syncEvery = Duration(minutes: 20);

  bool enabled(String uid) => !kIsWeb && _local.kvGet(_flag(uid))?.value == '1';

  /// Turn on (and save what is on the server now), or off (and delete the
  /// saved messages from this phone).
  Future<void> setEnabled(String uid, bool on) async {
    if (on) {
      _local.kvSet(_flag(uid), '1');
      await syncAll(uid, force: true);
    } else {
      _local.kvRemove(_flag(uid));
      _local.kvClear('keepSince:$uid:');
      _local.kvRemove(_syncedAt(uid));
      _local.clearPrefix(uid, _prefix);
    }
  }

  /// Messages saved on this phone for [uid].
  int count(String uid) => _local.countPrefix(uid, _prefix);

  /// Save a server answer for [chatId] (live chat listeners call this).
  void record(
    String uid,
    String chatId,
    Iterable<DocumentSnapshot<Map<String, dynamic>>> docs,
  ) =>
      recordEntries(uid, chatId, [
        for (final d in docs) (id: d.id, data: d.data(), pending: d.metadata.hasPendingWrites),
      ]);

  /// [record] for plain entries (also what the tests feed in).
  void recordEntries(
    String uid,
    String chatId,
    Iterable<({String id, Map<String, dynamic>? data, bool pending})> docs,
  ) {
    if (!enabled(uid)) return;
    final rows = <({String id, Map<String, dynamic> data, int sort})>[];
    var newest = 0;
    final timed = chatHasTimer(uid, chatId);
    for (final d in docs) {
      final data = d.data;
      if (data == null || d.pending) continue;
      final at = _ms(data['createdAt']);
      if (at == 0) continue;
      if (at > newest) newest = at;
      // Disappearing: never kept; the server stamps expiresAt a moment after
      // the message arrives, so an earlier copy is removed here.
      if (timed || data['expiresAt'] != null) {
        if (data['expiresAt'] != null) _local.remove(uid, coll(chatId), d.id);
        continue;
      }
      rows.add((id: d.id, data: jsonSafeMap(data), sort: at));
      _keepMedia(data);
    }
    _local.putAll(uid, coll(chatId), rows);
    if (newest > (_sinceMs(uid, chatId) ?? 0)) {
      _local.kvSet(_since(uid, chatId), '$newest');
    }
  }

  /// Save raw messages directly (used by message import).
  void recordRaw(
    String uid,
    String collection,
    Iterable<({String id, Map<String, dynamic> data, int sort})> rows,
  ) {
    if (!enabled(uid)) return;
    _local.putAll(uid, collection, rows.toList());
  }

  /// The chat's disappearing timer is on (from the chat copy on this phone).
  bool chatHasTimer(String uid, String chatId) {
    final sec = _local.get(uid, 'chat', chatId)?.data['disappearAfterSec'];
    return sec is num && sec > 0;
  }

  /// Saved messages of [chatId] sent before [before], newest first. Expired
  /// disappearing messages are not returned and are deleted from the phone.
  List<ChatMessage> older(
    String uid,
    String chatId,
    DateTime before, {
    required int limit,
  }) {
    if (!enabled(uid) || limit <= 0) return const [];
    final out = <ChatMessage>[];
    for (final d in _local.listBefore(
      uid,
      coll(chatId),
      before.millisecondsSinceEpoch,
      limit: limit,
    )) {
      final m = ChatMessage.fromMap(chatId, d.id, d.data);
      if (m.expiresAt != null) {
        // Saved before the server stamped it: it does not belong here.
        _local.remove(uid, coll(chatId), d.id);
        continue;
      }
      out.add(m);
    }
    return out;
  }

  bool _syncing = false;

  /// Save new messages of every chat in the chat list, including chats that
  /// were not opened (at most every [syncEvery] unless [force]).
  Future<void> syncAll(String uid, {bool force = false}) async {
    if (!enabled(uid) || _syncing) return;
    // The master data switch: saving every chat in the background waits for Wi-Fi.
    if (!force && !DataSaver.instance.backgroundSyncAllowed) return;
    final last = _local.kvGet(_syncedAt(uid));
    if (!force &&
        last != null &&
        DateTime.now().millisecondsSinceEpoch - last.savedAt <
            syncEvery.inMilliseconds) {
      return;
    }
    _syncing = true;
    try {
      final inbox = _local.list(uid, 'inbox');
      for (final row in inbox) {
        if (!enabled(uid)) return;
        final updated = _ms(row.data['updatedAt']);
        final since = _sinceMs(uid, row.id);
        if (since != null && updated != 0 && updated <= since) continue;
        Query<Map<String, dynamic>> q = _db
            .collection('chats')
            .doc(row.id)
            .collection('messages')
            .orderBy('createdAt');
        if (since != null) {
          q = q.startAfter([Timestamp.fromMillisecondsSinceEpoch(since)]);
        }
        try {
          final snap = await q.limit(500).get();
          if (!snap.metadata.isFromCache) record(uid, row.id, snap.docs);
        } catch (e) {
          debugPrint('[keep] ${row.id}: $e');
        }
      }
      _local.kvSet(_syncedAt(uid), '${DateTime.now().millisecondsSinceEpoch}');
    } finally {
      _syncing = false;
    }
  }

  int? _sinceMs(String uid, String chatId) =>
      int.tryParse(_local.kvGet(_since(uid, chatId))?.value ?? '');

  static int _ms(Object? v) => switch (v) {
    Timestamp t => t.millisecondsSinceEpoch,
    int i => i,
    _ => 0,
  };

  // ── Media: photos, video thumbnails and voice notes go to the phone ──
  // (videos and documents stay where they are: they are kept once opened).

  final _queue = Queue<Future<void> Function()>();
  final _queued = <String>{};
  bool _draining = false;

  void _keepMedia(Map<String, dynamic> m) {
    final media = m['media'];
    if (media is! Map) return;
    final type = m['type'];
    final path = media['path'];
    final thumb = media['thumbPath'];
    if (m['viewOnce'] == true || m['deletedForEveryone'] == true) return;
    // Auto-download choices (Settings > Storage and data): what is not
    // allowed on this network is fetched when the person taps it.
    final saver = DataSaver.instance;
    if (type == 'image' && path is String) {
      if (saver.autoDownload(MediaKind.photo)) {
        _enqueue(path, () => _image(path));
      }
    }
    if (type == 'video' &&
        thumb is String &&
        !(saver.ultra && saver.network != NetworkKind.wifi)) {
      _enqueue(thumb, () => _image(thumb));
    }
    if (type == 'voice' &&
        path is String &&
        saver.autoDownload(MediaKind.audio)) {
      _enqueue(
        path,
        () async =>
            VoicePlaybackController.keepVoiceNote(path, await _media.url(path)),
      );
    }
  }

  Future<void> _image(String path) async {
    if (await appImageCache.getFileFromCache(path) != null) return;
    await appImageCache.getSingleFile(await _media.url(path), key: path);
  }

  void _enqueue(String key, Future<void> Function() job) {
    if (kIsWeb || !_queued.add(key)) return;
    _queue.add(job);
    if (!_draining) unawaited(_drain());
  }

  Future<void> _drain() async {
    _draining = true;
    try {
      while (_queue.isNotEmpty) {
        try {
          await _queue.removeFirst()();
        } catch (_) {
          // Gone from the server already, or offline: shown as before.
        }
      }
    } finally {
      _draining = false;
    }
  }
}

final chatArchiveProvider = Provider<ChatArchive>(
  (ref) => ChatArchive(
    ref.watch(localDbProvider),
    ref.watch(firestoreProvider),
    ref.watch(mediaServiceProvider),
  ),
);

/// Whether this account keeps its chats on this phone.
class KeepChats extends Notifier<bool> {
  @override
  bool build() {
    final uid = ref.watch(currentUidProvider);
    return uid != null && ref.watch(chatArchiveProvider).enabled(uid);
  }

  Future<void> set(bool on) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    state = on;
    await ref.read(chatArchiveProvider).setEnabled(uid, on);
  }
}

final keepChatsProvider = NotifierProvider<KeepChats, bool>(KeepChats.new);
