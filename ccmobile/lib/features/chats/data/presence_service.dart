import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/domain/user_profile.dart';

/// Someone's presence as I am allowed to see it.
class Presence {
  const Presence({required this.online, this.lastSeen, this.hidden = false});
  final bool online;
  final DateTime? lastSeen;
  /// No last-seen time for me (their privacy, or mine: WhatsApp's two-way rule).
  final bool hidden;
  static const unknown = Presence(online: false, hidden: true);

  /// Online only while the heartbeat is fresh: an app that died without
  /// the disconnect reaching the server never stays "online".
  static const heartbeatEvery = Duration(seconds: 60);
  static const stale = Duration(seconds: 150);

  /// [hb]: last heartbeat (server time). Old app versions send none: their
  /// online flag is used as it is (the server's onDisconnect still clears it).
  static bool isOnline({required bool flag, int? hb, required int serverNow}) =>
      flag && (hb == null || serverNow - hb < stale.inMilliseconds);
}

/// Online / last seen, typing and recording, in the Realtime Database.
///
/// Paths (database.rules.json):
///   presence/{uid}    {online, hb}  heartbeat every minute while the app is open
///   lastSeen/{uid}    {at}          when the app was last open
///   activeChat/{uid}  chat on screen (only the functions read it: no push for it)
///   presenceAccess/{uid}            who may read the first two, kept by the
///                                   functions from Settings > Privacy (presence.ts)
/// The server clears "online" itself when the connection drops (onDisconnect),
/// also when the app is killed or the phone loses its network.
class PresenceService {
  PresenceService(this._db);
  final FirebaseDatabase _db;
  StreamSubscription<DatabaseEvent>? _connSub;
  StreamSubscription<DatabaseEvent>? _offsetSub;
  Timer? _heartbeat;
  String? _uid;
  String? _activeChat;
  bool _foreground = true;
  int _serverOffset = 0;

  DatabaseReference _me(String uid) => _db.ref('presence/$uid');
  DatabaseReference _seen(String uid) => _db.ref('lastSeen/$uid');
  DatabaseReference _active(String uid) => _db.ref('activeChat/$uid');

  int get serverNow => DateTime.now().millisecondsSinceEpoch + _serverOffset;

  /// Start publishing presence for [uid] (who sees it is up to the rules).
  void start(String uid, {bool isCompanion = false}) {
    if (isCompanion) return; // companions must not fight the primary device (RN rule)
    if (_uid == uid) return;
    stop();
    _uid = uid;
    _offsetSub = _db.ref('.info/serverTimeOffset').onValue.listen((e) {
      final v = e.snapshot.value;
      if (v is num) _serverOffset = v.toInt();
    });
    _connSub = _db.ref('.info/connected').onValue.listen((event) async {
      if (event.snapshot.value != true) return;
      // Queued on the server now, run by it when this connection goes away.
      await _me(uid).onDisconnect().set({'online': false}).catchError((_) {});
      await _seen(uid).onDisconnect().set({'at': ServerValue.timestamp}).catchError((_) {});
      await _active(uid).onDisconnect().remove().catchError((_) {});
      await _write();
    });
    _heartbeat = Timer.periodic(Presence.heartbeatEvery, (_) {
      if (_foreground) _write();
    });
  }

  Future<void> _write() async {
    final uid = _uid;
    if (uid == null) return;
    await _me(uid).set({'online': _foreground, 'hb': ServerValue.timestamp}).catchError((_) {});
    await _seen(uid).set({'at': ServerValue.timestamp}).catchError((_) {});
    final chat = _foreground ? _activeChat : null;
    await (chat == null ? _active(uid).remove() : _active(uid).set(chat)).catchError((_) {});
  }

  /// App moved to the foreground / background.
  Future<void> setOnline(bool online) {
    _foreground = online;
    return _write();
  }

  /// The chat currently on screen (functions skip pushes for it).
  Future<void> setActiveChat(String? chatId) {
    _activeChat = chatId;
    final uid = _uid;
    if (uid == null) return Future.value();
    final chat = _foreground ? chatId : null;
    return (chat == null ? _active(uid).remove() : _active(uid).set(chat)).catchError((_) {});
  }

  void stop() {
    _connSub?.cancel();
    _offsetSub?.cancel();
    _heartbeat?.cancel();
    _connSub = null;
    _offsetSub = null;
    _heartbeat = null;
    final uid = _uid;
    if (uid != null) {
      _me(uid).set({'online': false}).catchError((_) {});
      _seen(uid).set({'at': ServerValue.timestamp}).catchError((_) {});
      _active(uid).remove().catchError((_) {});
    }
    _uid = null;
  }

  /// [uid]'s presence. A path I may not read (their privacy) gives nothing.
  /// Re-checked every 30 s so a stale heartbeat turns into "last seen".
  Stream<Presence> watch(String uid) {
    late StreamController<Presence> out;
    Map? presence;
    int? seenAt;
    var presenceOk = false;
    StreamSubscription<DatabaseEvent>? a;
    StreamSubscription<DatabaseEvent>? b;
    Timer? tick;
    void emit() {
      if (!presenceOk) {
        out.add(seenAt == null ? Presence.unknown : Presence(online: false, lastSeen: DateTime.fromMillisecondsSinceEpoch(seenAt!)));
        return;
      }
      final p = presence;
      final hb = p?['hb'];
      final online = Presence.isOnline(flag: p?['online'] == true, hb: hb is num ? hb.toInt() : null, serverNow: serverNow);
      // Old app versions keep last seen in presence/{uid}.
      final legacy = p?['lastSeen'];
      final at = seenAt ?? (legacy is num && p?['hidden'] != true ? legacy.toInt() : null);
      out.add(Presence(online: online, lastSeen: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at), hidden: at == null));
    }

    out = StreamController<Presence>(
      onListen: () {
        a = _me(uid).onValue.listen((e) {
          presenceOk = true;
          final v = e.snapshot.value;
          presence = v is Map ? v : null;
          emit();
        }, onError: (_) {
          presenceOk = false;
          emit();
        });
        b = _seen(uid).onValue.listen((e) {
          final v = e.snapshot.value;
          final at = v is Map ? v['at'] : null;
          seenAt = at is num ? at.toInt() : null;
          emit();
        }, onError: (_) {
          seenAt = null;
          emit();
        });
        tick = Timer.periodic(const Duration(seconds: 30), (_) => emit());
      },
      onCancel: () {
        a?.cancel();
        b?.cancel();
        tick?.cancel();
      },
    );
    return out.stream;
  }

  // ── Typing and recording ──
  DatabaseReference _typing(String chatId, String uid) => _db.ref('typing/$chatId/$uid');
  DatabaseReference _recording(String chatId, String uid) => _db.ref('recording/$chatId/$uid');

  Future<void> setTyping(String chatId, String uid, bool typing) => _flag(_typing(chatId, uid), typing);

  /// "recording audio..." while a voice message is being recorded.
  Future<void> setRecording(String chatId, String uid, bool recording) => _flag(_recording(chatId, uid), recording);

  Future<void> _flag(DatabaseReference ref, bool on) async {
    if (on) {
      await ref.onDisconnect().remove();
      await ref.set(ServerValue.timestamp);
    } else {
      await ref.remove();
    }
  }

  /// uids typing in [chatId] within the last 6 seconds.
  Stream<Set<String>> watchTyping(String chatId, String me) => _recent(_db.ref('typing/$chatId'), me, 6000);

  /// uids recording in [chatId] (refreshed every few seconds while it lasts).
  Stream<Set<String>> watchRecording(String chatId, String me) => _recent(_db.ref('recording/$chatId'), me, 10000);

  Stream<Set<String>> _recent(DatabaseReference ref, String me, int withinMs) => ref.onValue.map((e) {
        final v = e.snapshot.value;
        if (v is! Map) return <String>{};
        final now = serverNow;
        return {
          for (final entry in v.entries)
            if (entry.key != me && entry.value is int && now - (entry.value as int) < withinMs) entry.key as String,
        };
      });
}

final presenceServiceProvider = Provider<PresenceService>((ref) {
  final s = PresenceService(ref.watch(realtimeDbProvider));
  ref.onDispose(s.stop);
  return s;
});

/// [uid]'s presence for me. My last seen set to Nobody: I see nobody's last
/// seen either (WhatsApp); online still shows if they allow it.
final presenceProvider = StreamProvider.family<Presence, String>((ref, uid) {
  final mine = ref.watch(mySettingsProvider.select((s) => s.value?.privacy.lastSeen));
  final me = ref.watch(currentUidProvider);
  return ref.watch(presenceServiceProvider).watch(uid).map((p) {
    if (uid != me && mine == PrivacyLevel.nobody && p.lastSeen != null) {
      return Presence(online: p.online, hidden: true);
    }
    return p;
  });
});
