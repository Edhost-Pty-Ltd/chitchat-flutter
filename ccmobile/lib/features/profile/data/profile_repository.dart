import 'package:cloud_firestore/cloud_firestore.dart';
import '../../personalisation/domain/profile_look.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/storage/cached_stream.dart';
import '../../../core/storage/local_db.dart';
import '../domain/user_profile.dart';

/// Full private privacy settings (users/{uid}/private/settings.privacy).
class PrivacySettings {
  const PrivacySettings({
    this.lastSeen = PrivacyLevel.contacts,
    this.profilePhoto = PrivacyLevel.contacts,
    this.about = PrivacyLevel.everyone,
    this.groups = PrivacyLevel.contacts,
    this.calls = PrivacyLevel.everyone,
    this.messages = PrivacyLevel.everyone,
    this.readReceipts = true,
    this.statusAudience = 'contacts',
    this.statusExcludedUsers = const [],
    this.statusIncludedUsers = const [],
    this.statusAllowReshare = false,
    this.lastSeenExcept = const [],
    this.onlineSameAsLastSeen = false,
    this.defaultDisappearSec = 0,
  });
  /// "My contacts except...": these people never see my last seen.
  final List<String> lastSeenExcept;
  /// Who sees when I am online: everyone (false) or the last-seen audience.
  final bool onlineSameAsLastSeen;

  /// Disappearing-messages timer new chats start with, in seconds (0 = off).
  /// Read by createDirectChat / createGroup (functions).
  final int defaultDisappearSec;

  final PrivacyLevel lastSeen;
  final PrivacyLevel profilePhoto;
  final PrivacyLevel about;
  final PrivacyLevel groups;
  final PrivacyLevel calls;

  /// Who may start a NEW chat with me (createDirectChat). Existing chats keep working.
  final PrivacyLevel messages;
  final bool readReceipts;

  /// contacts | except | only (RN Status privacy).
  final String statusAudience;
  final List<String> statusExcludedUsers;
  final List<String> statusIncludedUsers;
  final bool statusAllowReshare;

  factory PrivacySettings.fromMap(Map<String, dynamic> m) => PrivacySettings(
    lastSeen: PrivacyLevel.parse(m['lastSeen']),
    profilePhoto: PrivacyLevel.parse(m['profilePhoto']),
    about: PrivacyLevel.parse(m['about'], PrivacyLevel.everyone),
    groups: PrivacyLevel.parse(m['groups']),
    calls: PrivacyLevel.parse(m['calls'], PrivacyLevel.everyone),
    messages: PrivacyLevel.parse(m['messages'], PrivacyLevel.everyone),
    readReceipts: m['readReceipts'] != false,
    statusAudience: (m['statusAudience'] as String?) ?? 'contacts',
    statusExcludedUsers: List<String>.from(
      m['statusExcludedUsers'] ?? const [],
    ),
    statusIncludedUsers: List<String>.from(
      m['statusIncludedUsers'] ?? const [],
    ),
    statusAllowReshare: m['statusAllowReshare'] == true,
    lastSeenExcept: List<String>.from(m['lastSeenExcept'] ?? const []),
    onlineSameAsLastSeen: m['online'] == 'SameAsLastSeen',
    defaultDisappearSec: m['defaultDisappearSec'] is num ? (m['defaultDisappearSec'] as num).toInt() : 0,
  );

  Map<String, dynamic> toMap() => {
    'lastSeen': lastSeen.wire,
    'profilePhoto': profilePhoto.wire,
    'about': about.wire,
    'groups': groups.wire,
    'calls': calls.wire,
    'messages': messages.wire,
    'readReceipts': readReceipts,
    'statusAudience': statusAudience,
    'statusExcludedUsers': statusExcludedUsers,
    'statusIncludedUsers': statusIncludedUsers,
    'statusAllowReshare': statusAllowReshare,
    'lastSeenExcept': lastSeenExcept,
    'online': onlineSameAsLastSeen ? 'SameAsLastSeen' : 'Everyone',
    'defaultDisappearSec': defaultDisappearSec,
  };

  PrivacySettings copyWith({
    PrivacyLevel? lastSeen,
    PrivacyLevel? profilePhoto,
    PrivacyLevel? about,
    PrivacyLevel? groups,
    PrivacyLevel? calls,
    PrivacyLevel? messages,
    bool? readReceipts,
    String? statusAudience,
    List<String>? statusExcludedUsers,
    List<String>? statusIncludedUsers,
    bool? statusAllowReshare,
    List<String>? lastSeenExcept,
    bool? onlineSameAsLastSeen,
    int? defaultDisappearSec,
  }) => PrivacySettings(
    lastSeen: lastSeen ?? this.lastSeen,
    profilePhoto: profilePhoto ?? this.profilePhoto,
    about: about ?? this.about,
    groups: groups ?? this.groups,
    calls: calls ?? this.calls,
    messages: messages ?? this.messages,
    readReceipts: readReceipts ?? this.readReceipts,
    statusAudience: statusAudience ?? this.statusAudience,
    statusExcludedUsers: statusExcludedUsers ?? this.statusExcludedUsers,
    statusIncludedUsers: statusIncludedUsers ?? this.statusIncludedUsers,
    statusAllowReshare: statusAllowReshare ?? this.statusAllowReshare,
    lastSeenExcept: lastSeenExcept ?? this.lastSeenExcept,
    onlineSameAsLastSeen: onlineSameAsLastSeen ?? this.onlineSameAsLastSeen,
    defaultDisappearSec: defaultDisappearSec ?? this.defaultDisappearSec,
  );
}

class NotificationPrefs {
  const NotificationPrefs({
    this.messages = true,
    this.groups = true,
    this.calls = true,
    this.statusReactions = true,
    this.showPreview = true,
    this.messageSound,
    this.groupSound,
    this.callSound,
    this.chatSounds = const {},
  });
  final bool messages;
  final bool groups;
  final bool calls;
  final bool statusReactions;
  final bool showPreview;

  /// Chosen sound ids (null = the phone's default). The server reads
  /// [messageSound], [groupSound] and [chatSounds] to pick the push sound;
  /// [callSound] is used by this phone's incoming-call screen.
  final String? messageSound;
  final String? groupSound;
  final String? callSound;
  final Map<String, String> chatSounds;
  NotificationPrefs copyWith({
    bool? messages,
    bool? groups,
    bool? statusReactions,
    bool? showPreview,
    Object? messageSound = _keep,
    Object? groupSound = _keep,
    Object? callSound = _keep,
    Map<String, String>? chatSounds,
  }) => NotificationPrefs(
    messages: messages ?? this.messages,
    groups: groups ?? this.groups,
    calls: calls,
    statusReactions: statusReactions ?? this.statusReactions,
    showPreview: showPreview ?? this.showPreview,
    messageSound: identical(messageSound, _keep) ? this.messageSound : messageSound as String?,
    groupSound: identical(groupSound, _keep) ? this.groupSound : groupSound as String?,
    callSound: identical(callSound, _keep) ? this.callSound : callSound as String?,
    chatSounds: chatSounds ?? this.chatSounds,
  );
  static const _keep = Object();
  factory NotificationPrefs.fromMap(Map<String, dynamic> m) =>
      NotificationPrefs(
        messages: m['messages'] != false,
        groups: m['groups'] != false,
        calls: m['calls'] != false,
        statusReactions: m['statusReactions'] != false,
        showPreview: m['showPreview'] != false,
        messageSound: m['messageSound'] as String?,
        groupSound: m['groupSound'] as String?,
        callSound: m['callSound'] as String?,
        chatSounds: {
          for (final e in ((m['chatSounds'] as Map?) ?? const {}).entries)
            if (e.value is String) e.key as String: e.value as String,
        },
      );
  Map<String, dynamic> toMap() => {
    'messages': messages,
    'groups': groups,
    'calls': calls,
    'statusReactions': statusReactions,
    'showPreview': showPreview,
    if (messageSound != null) 'messageSound': messageSound,
    if (groupSound != null) 'groupSound': groupSound,
    if (callSound != null) 'callSound': callSound,
    if (chatSounds.isNotEmpty) 'chatSounds': chatSounds,
  };
}
class BlockedUser {
  const BlockedUser({
    required this.uid,
    this.displayName,
    this.photoPath,
    this.phoneNumber,
    this.blockedAt,
  });
  final String uid;
  final String? displayName;
  final String? photoPath;
  final String? phoneNumber;
  final DateTime? blockedAt;
}

class ProfileRepository {
  ProfileRepository(this._db, this._api, {LocalDb? local, this._owner})
    : _local = local ?? LocalDb.disabled();
  final FirebaseFirestore _db;
  final FunctionsApi _api;
  final LocalDb _local;
  final String? _owner;

  DocumentReference<Map<String, dynamic>> _user(String uid) =>
      _db.collection('users').doc(uid);

  static UserProfile _decode(
    String id,
    Map<String, dynamic> m, {
    bool pending = false,
  }) => UserProfile.fromMap(id, m);

  /// Live profile, painted from SQLite first. Used for my own profile.
  Stream<UserProfile?> watchProfile(String uid) {
    final owner = _owner ?? uid;
    return cachedDoc(
      db: _local,
      owner: owner,
      coll: 'profile',
      ref: _user(uid),
      decode: _decode,
    );
  }

  /// Someone else's profile without a standing listener: the SQLite copy,
  /// refreshed with one read when it is older than [maxAge]. A chat list of
  /// 50 people then costs 50 reads every few hours instead of 50 listeners
  /// on every launch.
  Stream<UserProfile?> profileCached(
    String uid, {
    required Duration maxAge,
  }) async* {
    final owner = _owner;
    final cached = owner == null ? null : _local.get(owner, 'profile', uid);
    if (cached != null) yield UserProfile.fromMap(uid, cached.data);
    if (cached != null && !cached.olderThan(maxAge)) return;
    try {
      final s = await _user(uid).get();
      if (owner != null && !s.metadata.isFromCache) {
        if (s.exists) {
          _local.put(owner, 'profile', uid, jsonSafeMap(s.data()!));
        } else {
          _local.remove(owner, 'profile', uid);
        }
      }
      yield s.exists ? UserProfile.fromMap(s.id, s.data()!) : null;
    } catch (_) {
      if (cached == null) rethrow;
    }
  }

  /// Re-reads [uid]'s profile into the cache when the copy is older than
  /// [age]. True when a newer copy was stored.
  Future<bool> refreshIfOlder(String uid, Duration age) async {
    final owner = _owner;
    if (owner == null) return false;
    final cached = _local.get(owner, 'profile', uid);
    if (cached != null && !cached.olderThan(age)) return false;
    try {
      final s = await _user(uid).get(const GetOptions(source: Source.server));
      if (s.exists) {
        _local.put(owner, 'profile', uid, jsonSafeMap(s.data()!));
      } else {
        _local.remove(owner, 'profile', uid);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<UserProfile?> getProfile(String uid) async {
    final s = await _user(uid).get();
    return s.exists ? UserProfile.fromMap(s.id, s.data()!) : null;
  }

  Future<void> updateProfile(
    String uid, {
    String? displayName,
    String? about,
    String? photoPath,
    bool clearPhoto = false,
    BusinessInfo? business,
  }) {
    return _user(uid).update({
      'displayName': ?displayName,
      if (displayName != null) 'displayNameLower': displayName.toLowerCase(),
      'about': ?about,
      if (clearPhoto) 'photoPath': null else 'photoPath': ?photoPath,
      if (business != null) 'business': business.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Profile effect, header theme and animated photo (users/{uid}.look).
  Future<void> updateLook(String uid, ProfileLook look) => _user(uid).update({
        'look': look.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

  Stream<({PrivacySettings privacy, NotificationPrefs notifications})>
  watchSettings(String uid) =>
      _user(uid).collection('private').doc('settings').snapshots().map((s) {
        final m = s.data() ?? const {};
        return (
          privacy: PrivacySettings.fromMap(
            Map<String, dynamic>.from(m['privacy'] ?? const {}),
          ),
          notifications: NotificationPrefs.fromMap(
            Map<String, dynamic>.from(m['notifications'] ?? const {}),
          ),
        );
      });

  /// Saves the private settings and mirrors the public subset onto the profile.
  Future<void> updatePrivacy(String uid, PrivacySettings p) async {
    final batch = _db.batch();
    batch.set(_user(uid).collection('private').doc('settings'), {
      'privacy': p.toMap(),
    }, SetOptions(merge: true));
    batch.update(_user(uid), {
      'privacyPublic': {
        'lastSeen': p.lastSeen.wire,
        'profilePhoto': p.profilePhoto.wire,
        'about': p.about.wire,
        'groups': p.groups.wire,
        'calls': p.calls.wire,
        'messages': p.messages.wire,
        'readReceipts': p.readReceipts,
      },
      'updatedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  Future<void> updateNotifications(String uid, NotificationPrefs n) =>
      _user(uid)
          .collection('private')
          .doc('settings')
          .set({'notifications': n.toMap()}, SetOptions(mergeFields: ['notifications']));

  Stream<List<BlockedUser>> watchBlocked(String uid) =>
      _user(uid)
          .collection('blocked')
          .snapshots()
          .map(
            (q) => q.docs
                .map(
                  (d) => BlockedUser(
                    uid: d.id,
                    displayName: d.data()['displayName'] as String?,
                    photoPath: d.data()['photoPath'] as String?,
                    phoneNumber: d.data()['phoneNumber'] as String?,
                    blockedAt: (d.data()['blockedAt'] as Timestamp?)?.toDate(),
                  ),
                )
                .toList(),
          );

  Future<void> block(String uid, UserProfile other) =>
      _user(uid).collection('blocked').doc(other.uid).set({
        'displayName': other.displayName,
        'photoPath': other.photoPath,
        'phoneNumber': other.phoneNumber,
        'blockedAt': FieldValue.serverTimestamp(),
      });

  Future<void> unblock(String uid, String otherUid) =>
      _user(uid).collection('blocked').doc(otherUid).delete();

  Future<void> report({
    required String reporterId,
    required String reportedId,
    required String reason,
    String? chatId,
    String? messageId,
    String? details,
  }) => _db.collection('reports').add({
    'reporterId': reporterId,
    'reportedId': reportedId,
    'reason': reason,
    'chatId': ?chatId,
    'messageId': ?messageId,
    'details': ?details,
    'status': 'open',
    'createdAt': FieldValue.serverTimestamp(),
  });

  Stream<Set<String>> watchPeers(String uid) =>
      _user(uid)
          .collection('peers')
          .snapshots()
          .map((q) => q.docs.map((d) => d.id).toSet());

  Stream<Map<String, int>> watchStats(String uid) =>
      _user(uid)
          .collection('stats')
          .doc('counters')
          .snapshots()
          .map(
            (s) => {
              for (final e in (s.data() ?? const {}).entries)
                if (e.value is num) e.key: (e.value as num).toInt(),
            },
          );

  Future<void> recordProfileView(String viewedUid) =>
      _api.recordProfileView(viewedUid).catchError((_) {});
}

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(
    ref.watch(firestoreProvider),
    ref.watch(functionsApiProvider),
    local: ref.watch(localDbProvider),
    owner: ref.watch(currentUidProvider),
  ),
);

/// How old a cached profile of someone else may be before it is read again.
const kProfileMaxAge = Duration(hours: 6);

/// Any user's public profile, shared across screens by uid. Cached on the
/// device and re-read at most every [kProfileMaxAge], so chat rows cost no
/// reads on launch. Opening their profile screen refreshes it
/// ([ProfileRepository.refreshIfOlder]).
final userProfileProvider = StreamProvider.autoDispose
    .family<UserProfile?, String>((ref, uid) {
      cacheFor(ref, const Duration(minutes: 30));
      return ref
          .watch(profileRepositoryProvider)
          .profileCached(uid, maxAge: kProfileMaxAge);
    });

final mySettingsProvider = StreamProvider((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) {
    return const Stream<
      ({PrivacySettings privacy, NotificationPrefs notifications})
    >.empty();
  }
  return ref.watch(profileRepositoryProvider).watchSettings(uid);
});

final blockedUsersProvider = StreamProvider<List<BlockedUser>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(profileRepositoryProvider).watchBlocked(uid);
});

final blockedIdsProvider = Provider<Set<String>>(
  (ref) =>
      ref.watch(blockedUsersProvider).value?.map((b) => b.uid).toSet() ??
      const {},
);

/// People I share a chat with ("contacts" for privacy purposes).
final peersProvider = StreamProvider<Set<String>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(profileRepositoryProvider).watchPeers(uid);
});

final myStatsProvider = StreamProvider<Map<String, int>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(profileRepositoryProvider).watchStats(uid);
});
