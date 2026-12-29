import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/storage/media_service.dart';
import '../domain/sticker.dart';

/// My sticker collection: files in Storage (stickers/{uid}/{id}.{ext}) and one
/// users/{uid}/stickers/{id} document each.
///
/// Access: only I can list or change my collection (Firestore rules). The
/// files can be read by any signed-in user, like every chat attachment, so a
/// sticker sent in a chat shows for its members. Removing a sticker from my
/// collection leaves its file, so stickers I already sent keep showing in
/// those chats.
class StickerRepository {
  StickerRepository(this._db, this._media);

  final FirebaseFirestore _db;
  final MediaService _media;

  /// Largest sticker upload (the editor exports far less; this caps a video
  /// that could not be cut on this device). Same limit as storage.rules.
  static const maxBytes = 20 * 1024 * 1024;

  CollectionReference<Map<String, dynamic>> _col(String uid) => _db.collection('users').doc(uid).collection('stickers');

  Stream<List<Sticker>> watch(String uid) => _col(uid)
      .orderBy('createdAt', descending: true)
      .limit(300)
      .snapshots(includeMetadataChanges: true)
      .map((q) => [for (final d in q.docs) Sticker.fromDoc(d.id, d.data())]);

  /// Uploads [file] and adds it to my collection.
  Future<Sticker> create(
    String uid,
    File file, {
    required bool isVideo,
    required int width,
    required int height,
    int? startMs,
    int? endMs,
  }) async {
    final up = await _media.upload(file, folder: 'stickers/$uid', maxBytes: maxBytes);
    final id = up.path.split('/').last.split('.').first;
    final sticker = Sticker(
      id: id,
      path: up.path,
      isVideo: isVideo,
      width: width,
      height: height,
      startMs: startMs,
      endMs: endMs,
    );
    await _col(uid).doc(id).set(sticker.toDoc());
    return sticker;
  }

  /// Copies a sticker from a chat into my collection (download, then upload
  /// under my own folder, so it stays mine if the sender removes theirs).
  /// Returns false when I already have it.
  Future<bool> saveCopy(String uid, Sticker s) async {
    final have = await _col(uid).where('path', isEqualTo: s.path).limit(1).get();
    if (have.docs.isNotEmpty) return false;
    // Already in my own folder (my sticker sent to a chat).
    if (s.path.startsWith('stickers/$uid/')) return false;
    final file = await _media.download(s.path, fileName: s.path.split('/').last);
    await create(
      uid,
      file,
      isVideo: s.isVideo,
      width: s.width,
      height: s.height,
      startMs: s.startMs,
      endMs: s.endMs,
    );
    return true;
  }

  /// Removes a sticker from my collection (its file stays, see above).
  Future<void> remove(String uid, String id) => _col(uid).doc(id).delete();
}

final stickerRepositoryProvider = Provider<StickerRepository>(
  (ref) => StickerRepository(ref.watch(firestoreProvider), ref.watch(mediaServiceProvider)),
);

/// My stickers, newest first.
final myStickersProvider = StreamProvider<List<Sticker>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(stickerRepositoryProvider).watch(uid);
});

/// Ids of the stickers I used last, newest first (kept on this phone).
class RecentStickers extends Notifier<List<String>> {
  static const _key = 'recent_stickers_v1';
  static const max = 12;

  SharedPreferences? get _prefs {
    try {
      return ref.read(sharedPrefsProvider);
    } catch (_) {
      return null; // Not set up (tests).
    }
  }

  @override
  List<String> build() => _prefs?.getStringList(_key) ?? const [];

  void used(String id) {
    state = [id, ...state.where((e) => e != id)].take(max).toList();
    _prefs?.setStringList(_key, state);
  }
}

final recentStickersProvider = NotifierProvider<RecentStickers, List<String>>(RecentStickers.new);
