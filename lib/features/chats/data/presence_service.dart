import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';

class Presence {
  const Presence({required this.online, this.lastSeen, this.hidden = false});
  final bool online;
  final DateTime? lastSeen;
  final bool hidden;
  static const unknown = Presence(online: false, hidden: true);
}

/// Online / last seen and typing indicators in the Realtime Database.
/// onDisconnect() marks the user offline even if the app is killed.
class PresenceService {
  PresenceService(this._db);
  final FirebaseDatabase _db;
  StreamSubscription<DatabaseEvent>? _connSub;
  String? _uid;
  bool _hideLastSeen = false;
  String? _activeChat;

  DatabaseReference _me(String uid) => _db.ref('presence/$uid');

  /// Start writing presence for [uid]. With [hideLastSeen] the user still
  /// appears online in chats but no last-seen time is published.
  void start(String uid, {required bool hideLastSeen, bool isCompanion = false}) {
    if (isCompanion) return; // companions must not fight the primary device (RN rule)
    if (_uid == uid && _hideLastSeen == hideLastSeen) return;
    stop();
    _uid = uid;
    _hideLastSeen = hideLastSeen;
    _connSub = _db.ref('.info/connected').onValue.listen((event) async {
      if (event.snapshot.value != true) return;
      final ref = _me(uid);
      await ref.onDisconnect().set({
        'online': false,
        'hidden': _hideLastSeen,
        if (!_hideLastSeen) 'lastSeen': ServerValue.timestamp,
      });
      await _write(online: true);
    });
  }

  Future<void> _write({required bool online}) async {
    final uid = _uid;
    if (uid == null) return;
    await _me(uid).set({
      'online': online,
      'hidden': _hideLastSeen,
      if (!_hideLastSeen) 'lastSeen': ServerValue.timestamp,
      if (online && _activeChat != null) 'activeChat': _activeChat,
    }).catchError((_) {});
  }

  /// App moved to foreground/background.
  Future<void> setOnline(bool online) => _write(online: online);

  /// The chat currently on screen (functions skip pushes for it).
  Future<void> setActiveChat(String? chatId) {
    _activeChat = chatId;
    return _write(online: true);
  }

  void stop() {
    _connSub?.cancel();
    _connSub = null;
    final uid = _uid;
    if (uid != null) {
      _me(uid).set({'online': false, 'hidden': _hideLastSeen, if (!_hideLastSeen) 'lastSeen': ServerValue.timestamp}).catchError((_) {});
    }
    _uid = null;
  }

  Stream<Presence> watch(String uid) => _me(uid).onValue.map((e) {
        final v = e.snapshot.value;
        if (v is! Map) return Presence.unknown;
        final ts = v['lastSeen'];
        return Presence(
          online: v['online'] == true,
          hidden: v['hidden'] == true,
          lastSeen: ts is int ? DateTime.fromMillisecondsSinceEpoch(ts) : null,
        );
      });

  // ── Typing ──
  DatabaseReference _typing(String chatId, String uid) => _db.ref('typing/$chatId/$uid');

  Future<void> setTyping(String chatId, String uid, bool typing) async {
    final ref = _typing(chatId, uid);
    if (typing) {
      await ref.onDisconnect().remove();
      await ref.set(ServerValue.timestamp);
    } else {
      await ref.remove();
    }
  }

  /// uids typing in [chatId] within the last 6 seconds.
  Stream<Set<String>> watchTyping(String chatId, String me) => _db.ref('typing/$chatId').onValue.map((e) {
        final v = e.snapshot.value;
        if (v is! Map) return <String>{};
        final now = DateTime.now().millisecondsSinceEpoch;
        return {
          for (final entry in v.entries)
            if (entry.key != me && entry.value is int && now - (entry.value as int) < 6000) entry.key as String,
        };
      });
}

final presenceServiceProvider = Provider<PresenceService>((ref) {
  final s = PresenceService(ref.watch(realtimeDbProvider));
  ref.onDispose(s.stop);
  return s;
});

final presenceProvider = StreamProvider.family<Presence, String>((ref, uid) => ref.watch(presenceServiceProvider).watch(uid));
