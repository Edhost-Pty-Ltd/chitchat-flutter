import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/local_prefs.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/utils/content_filter.dart';
import '../../../core/utils/firestore_parsing.dart';
import '../../../app/brand_config.dart';
import '../../profile/data/profile_repository.dart';
import '../domain/status_models.dart';

/// Status updates (RN hooks/useStatus.ts). The owner computes who may see
/// each status (`viewers`) from their status privacy when posting; the rules
/// only let those people read it, and only until `expiresAt`.
class StatusRepository {
  StatusRepository(this._db, this._media, this._prefs, this._filter);

  final FirebaseFirestore _db;
  final MediaService _media;
  final SharedPreferences _prefs;
  final bool _filter;

  static const _viewedKey = 'viewed_statuses_v1';
  static const lifetime = Duration(hours: 24);

  CollectionReference<Map<String, dynamic>> get _statuses => _db.collection('statuses');

  Stream<List<StatusItem>> watchMine(String uid) => _statuses
      .where('ownerId', isEqualTo: uid)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((q) => q.docs.map(StatusItem.fromDoc).where((s) => !s.expired).toList().reversed.toList());

  /// Statuses shared with me. The lower bound is a few minutes ahead of this
  /// device's clock: the rules can only allow the query when the bound is not
  /// earlier than the server time (see firestore.rules.test.ts).
  Stream<List<StatusItem>> watchFeed(String uid) => _statuses
      .where('viewers', arrayContains: uid)
      .where('expiresAt', isGreaterThan: Timestamp.fromDate(DateTime.now().add(const Duration(minutes: 5))))
      .snapshots()
      .map((q) => q.docs.map(StatusItem.fromDoc).where((s) => s.ownerId != uid).toList());

  /// Who sees a new status, from my privacy setting (RN StatusPrivacySheet):
  /// my ChitChat contacts, all except some, or only some.
  List<String> audienceFor(PrivacySettings privacy, List<String> contactUids, Set<String> blocked) {
    final List<String> base = switch (privacy.statusAudience) {
      'only' => privacy.statusIncludedUsers,
      'except' => contactUids.where((u) => !privacy.statusExcludedUsers.contains(u)).toList(),
      _ => contactUids,
    };
    return base.where((u) => !blocked.contains(u)).toSet().take(5000).toList();
  }

  String newId() => _statuses.doc().id;

  Map<String, dynamic> _base(String uid, String ownerName, StatusType type, List<String> viewers, PrivacySettings privacy) {
    final now = DateTime.now();
    return {
      'ownerId': uid,
      'ownerName': ownerName,
      'type': type.name,
      'viewers': viewers,
      'audience': privacy.statusAudience,
      'allowReshare': privacy.statusAllowReshare,
      'createdAt': FieldValue.serverTimestamp(),
      // The rule caps this at request.time + 24 h 10 min; a slightly early
      // device clock is still inside that window.
      'expiresAt': Timestamp.fromDate(now.add(lifetime)),
    };
  }

  String? _clean(String? text) {
    if (text == null) return null;
    final t = text.trim();
    if (t.isEmpty) return null;
    return _filter ? filterContent(t).text : t;
  }

  /// Returns the new status id.
  Future<String> postText(
    String uid, {
    required String ownerName,
    required String text,
    required int backgroundColor,
    required int textColor,
    required List<String> viewers,
    required PrivacySettings privacy,
  }) async {
    final id = newId();
    await _statuses.doc(id).set({
      ..._base(uid, ownerName, StatusType.text, viewers, privacy),
      'text': _clean(text),
      'backgroundColor': backgroundColor,
      'textColor': textColor,
      'durationMs': 5000,
    });
    return id;
  }

  /// Tagged people also get to see the status, whatever the privacy list says
  /// (they were named in it on purpose), unless they are blocked.
  List<String> _withMentions(List<String> viewers, List<StatusMention> mentions) =>
      {...viewers, for (final m in mentions) m.uid}.take(5000).toList();

  Map<String, dynamic> _mentionFields(List<StatusMention> mentions) => mentions.isEmpty
      ? const {}
      : {
          'mentions': [for (final m in mentions) m.uid],
          'mentionNames': [for (final m in mentions) m.name],
        };

  /// Photo or video status. [overlay] is the transparent drawing/text layer
  /// for videos (photos have their edits burned in before this is called).
  /// Returns the new status id.
  Future<String> postMedia(
    String uid, {
    required String ownerName,
    required File file,
    required bool isVideo,
    String? caption,
    int? durationMs,
    File? overlay,
    bool muted = false,
    List<StatusMention> mentions = const [],
    required List<String> viewers,
    required PrivacySettings privacy,
    void Function(double progress)? onProgress,
  }) async {
    final id = newId();
    final source = isVideo ? file : await _media.compressImage(file, maxEdge: 1600);
    final upload = await _media.upload(source, folder: 'statuses/$uid/$id', maxBytes: MediaLimits.statusBytes, onProgress: onProgress);
    String? overlayPath;
    try {
      if (overlay != null) {
        overlayPath = (await _media.upload(overlay, folder: 'statuses/$uid/$id', maxBytes: 8 * 1024 * 1024)).path;
      }
      await _statuses.doc(id).set({
        ..._base(uid, ownerName, isVideo ? StatusType.video : StatusType.image, _withMentions(viewers, mentions), privacy),
        'mediaPath': upload.path,
        'caption': _clean(caption),
        'durationMs': isVideo ? durationMs : 5000,
        'overlayPath': ?overlayPath,
        if (isVideo && muted) 'muted': true,
        ..._mentionFields(mentions),
      });
      return id;
    } catch (e) {
      await _media.delete(upload.path);
      if (overlayPath != null) await _media.delete(overlayPath);
      throw AppException.from(e);
    }
  }

  /// Voice status: a recorded clip on a coloured card. Returns the new id.
  Future<String> postVoice(
    String uid, {
    required String ownerName,
    required File file,
    required int durationMs,
    required int backgroundColor,
    required List<String> viewers,
    required PrivacySettings privacy,
    void Function(double progress)? onProgress,
  }) async {
    final id = newId();
    final upload = await _media.upload(file, folder: 'statuses/$uid/$id', maxBytes: MediaLimits.statusBytes, onProgress: onProgress);
    try {
      await _statuses.doc(id).set({
        ..._base(uid, ownerName, StatusType.voice, viewers, privacy),
        'mediaPath': upload.path,
        'durationMs': durationMs.clamp(1000, 60000),
        'backgroundColor': backgroundColor,
        'textColor': 0xFFFFFFFF,
      });
      return id;
    } catch (e) {
      await _media.delete(upload.path);
      throw AppException.from(e);
    }
  }

  // ── Archive (expired statuses kept 30 days, owner only) ──
  CollectionReference<Map<String, dynamic>> _archive(String uid) =>
      _db.collection('users').doc(uid).collection('statusArchive');

  Stream<List<StatusItem>> watchArchive(String uid) => _archive(uid)
      .orderBy('createdAt', descending: true)
      .limit(300)
      .snapshots()
      .map((q) => q.docs.map(StatusItem.archivedDoc).toList());

  Future<void> deleteArchived(String uid, StatusItem s) async {
    await _archive(uid).doc(s.id).delete();
    for (final p in [s.mediaPath, s.thumbPath, s.overlayPath]) {
      if (p != null) await _media.delete(p).catchError((_) {});
    }
  }

  Future<void> delete(StatusItem s) async {
    await _statuses.doc(s.id).delete();
    if (s.mediaPath != null) await _media.delete(s.mediaPath!);
    if (s.thumbPath != null) await _media.delete(s.thumbPath!);
    if (s.overlayPath != null) await _media.delete(s.overlayPath!);
  }

  Future<void> updateCaption(String statusId, String? caption) =>
      _statuses.doc(statusId).update({'caption': _clean(caption)});

  // ── Views ──
  Set<String> get viewedIds => (_prefs.getStringList(_viewedKey) ?? const []).toSet();

  /// Record that I saw [s]: once on the server (views/{me}, create-only) and
  /// in a local set that drives the Recent / Viewed sections.
  /// Companions keep only the local set (RN: no view receipts from a linked device).
  Future<void> markViewed(StatusItem s, String me, String myName, {bool recordOnServer = true}) async {
    final viewed = viewedIds;
    if (viewed.contains(s.id)) return;
    // Keep the local list small; statuses live 24 h.
    final next = [...viewed, s.id];
    await _prefs.setStringList(_viewedKey, next.length > 500 ? next.sublist(next.length - 500) : next);
    if (!recordOnServer) return;
    try {
      await _statuses.doc(s.id).collection('views').doc(me).set({'viewedAt': FieldValue.serverTimestamp(), 'viewerName': myName});
    } catch (_) {
      // Already recorded (create-only), expired, or a companion device.
    }
  }

  Stream<List<StatusView>> watchViews(String statusId) => _statuses
      .doc(statusId)
      .collection('views')
      .orderBy('viewedAt', descending: true)
      .snapshots()
      .map((q) => q.docs
          .map((d) => StatusView(viewerUid: d.id, viewerName: readString(d.data()['viewerName']), viewedAt: readTime(d.data()['viewedAt'])))
          .toList());

  // ── Reactions ──
  Stream<List<StatusReaction>> watchReactions(String statusId) => _statuses
      .doc(statusId)
      .collection('reactions')
      .snapshots()
      .map((q) => q.docs.map((d) => _reaction(d.id, d.data())).toList());

  Stream<StatusReaction?> watchMyReaction(String statusId, String me) =>
      _statuses.doc(statusId).collection('reactions').doc(me).snapshots().map((d) => d.exists ? _reaction(d.id, d.data()!) : null);

  StatusReaction _reaction(String uid, Map<String, dynamic> m) => StatusReaction(
        uid: uid,
        emoji: readString(m['emoji']),
        liked: readBool(m['liked']),
        reactorName: readString(m['reactorName']),
        at: readTime(m['at']),
      );

  Future<void> setLiked(String statusId, String me, String myName, bool liked) {
    final ref = _statuses.doc(statusId).collection('reactions').doc(me);
    if (!liked) return ref.delete();
    return ref.set({'emoji': null, 'liked': true, 'at': FieldValue.serverTimestamp(), 'reactorName': myName});
  }

  /// Send (or replace) an emoji reaction on a status. Pass null to clear it.
  Future<void> setEmoji(String statusId, String me, String myName, String? emoji) {
    final ref = _statuses.doc(statusId).collection('reactions').doc(me);
    if (emoji == null) return ref.delete();
    return ref.set({
      'emoji': emoji,
      'liked': false,
      'at': FieldValue.serverTimestamp(),
      'reactorName': myName,
    });
  }

  // ── Hidden people (users/{uid}/statusMutes) ──
  Stream<Set<String>> watchMuted(String uid) =>
      _db.collection('users').doc(uid).collection('statusMutes').snapshots().map((q) => q.docs.map((d) => d.id).toSet());

  Future<void> setMuted(String uid, String otherUid, bool muted) {
    final ref = _db.collection('users').doc(uid).collection('statusMutes').doc(otherUid);
    return muted ? ref.set({'at': FieldValue.serverTimestamp()}) : ref.delete();
  }
}

final statusRepositoryProvider = Provider<StatusRepository>((ref) => StatusRepository(
      ref.watch(firestoreProvider),
      ref.watch(mediaServiceProvider),
      ref.watch(sharedPrefsProvider),
      ref.watch(brandProvider).features.contentFilter,
    ));

final myStatusesProvider = StreamProvider<List<StatusItem>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(statusRepositoryProvider).watchMine(uid);
});

/// My expired statuses (Status archive), newest first.
final statusArchiveProvider = StreamProvider<List<StatusItem>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(statusRepositoryProvider).watchArchive(uid);
});

final _feedProvider = StreamProvider<List<StatusItem>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(statusRepositoryProvider).watchFeed(uid);
});

final mutedStatusOwnersProvider = StreamProvider<Set<String>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(statusRepositoryProvider).watchMuted(uid);
});

/// Bumped after the viewer marks items viewed, so the sections re-sort.
class ViewedStatuses extends Notifier<Set<String>> {
  @override
  Set<String> build() => ref.read(statusRepositoryProvider).viewedIds;

  void refresh() => state = ref.read(statusRepositoryProvider).viewedIds;
}

final viewedStatusesProvider = NotifierProvider<ViewedStatuses, Set<String>>(ViewedStatuses.new);

/// Statuses shared with me, grouped per person, newest person first. The owner
/// chose me as a viewer, so people I have not saved still show (by number).
final statusFeedProvider = Provider<AsyncValue<({List<StatusGroup> recent, List<StatusGroup> viewed, List<StatusGroup> hidden})>>((ref) {
  final feed = ref.watch(_feedProvider);
  final muted = ref.watch(mutedStatusOwnersProvider).value ?? const <String>{};
  final viewed = ref.watch(viewedStatusesProvider);
  final blocked = ref.watch(blockedIdsProvider);
  return feed.whenData((items) {
    final byOwner = <String, List<StatusItem>>{};
    for (final s in items) {
      if (blocked.contains(s.ownerId)) continue;
      (byOwner[s.ownerId] ??= []).add(s);
    }
    final groups = [
      for (final e in byOwner.entries)
        StatusGroup(
          ownerId: e.key,
          items: e.value..sort((a, b) => (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0))),
        ),
    ]..sort((a, b) => (b.latestAt ?? DateTime(0)).compareTo(a.latestAt ?? DateTime(0)));
    final recent = <StatusGroup>[];
    final seen = <StatusGroup>[];
    final hidden = <StatusGroup>[];
    for (final g in groups) {
      if (muted.contains(g.ownerId)) {
        hidden.add(g);
      } else if (g.items.any((s) => !viewed.contains(s.id))) {
        recent.add(g);
      } else {
        seen.add(g);
      }
    }
    return (recent: recent, viewed: seen, hidden: hidden);
  });
});

/// Dot on the Updates tab (RN useUnviewedStatus).
final hasUnviewedStatusProvider = Provider<bool>((ref) => ref.watch(statusFeedProvider).value?.recent.isNotEmpty ?? false);
