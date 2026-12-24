import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/local_prefs.dart';
import 'chat_repository.dart';

/// Where someone sharing their live location is now:
/// chats/{chatId}/live/{messageId} (firestore.rules: only they write it).
class LiveLocation {
  const LiveLocation({
    required this.uid,
    required this.lat,
    required this.lng,
    required this.until,
    this.accuracy,
    this.heading,
    this.updatedAt,
    this.stopped = false,
  });

  final String uid;
  final double lat;
  final double lng;
  final double? accuracy;
  final double? heading;
  final DateTime? updatedAt;
  final DateTime until;
  final bool stopped;

  bool get active => !stopped && until.isAfter(DateTime.now());

  static LiveLocation? fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    if (m == null) return null;
    final lat = (m['lat'] as num?)?.toDouble();
    final lng = (m['lng'] as num?)?.toDouble();
    final until = m['until'];
    if (lat == null || lng == null || until is! Timestamp) return null;
    final at = m['updatedAt'];
    return LiveLocation(
      uid: m['uid'] as String? ?? '',
      lat: lat,
      lng: lng,
      accuracy: (m['accuracy'] as num?)?.toDouble(),
      heading: (m['heading'] as num?)?.toDouble(),
      updatedAt: at is Timestamp ? at.toDate() : null,
      until: until.toDate(),
      stopped: m['stopped'] == true,
    );
  }
}

typedef LiveKey = ({String chatId, String messageId});

/// The live position for one live-location message, as it moves.
final liveLocationProvider = StreamProvider.autoDispose.family<LiveLocation?, LiveKey>((ref, k) {
  return ref
      .watch(firestoreProvider)
      .collection('chats')
      .doc(k.chatId)
      .collection('live')
      .doc(k.messageId)
      .snapshots()
      .map(LiveLocation.fromDoc);
});

/// My live-location shares: one position stream for all of them, written to
/// each share's live document (when I moved, at most every few seconds),
/// stopped when its time is up or I stop it. Shares survive an app restart
/// until they end. The phone sends updates while ChitChat is open.
class LiveLocationSharer {
  LiveLocationSharer(this._ref);
  final Ref _ref;

  static const _prefsKey = 'live_location_shares_v1';
  static const minInterval = Duration(seconds: 4);
  static const minMetres = 10.0;

  final _shares = <String, _Share>{}; // by messageId
  StreamSubscription<Position>? _positions;
  Position? _last;

  /// Which messages I am sharing right now (cards show "Stop sharing").
  final sharing = ValueNotifier<Set<String>>(const {});

  FirebaseFirestore get _db => _ref.read(firestoreProvider);

  DocumentReference<Map<String, dynamic>> _doc(String chatId, String messageId) =>
      _db.collection('chats').doc(chatId).collection('live').doc(messageId);

  /// Start sharing in [chatId] for [duration]: posts the live-location card.
  Future<void> start({
    required String chatId,
    required String uid,
    required Duration duration,
    required Position from,
  }) async {
    final until = DateTime.now().add(duration);
    final messageId = await _ref.read(chatRepositoryProvider).sendLiveLocation(
          chatId,
          uid,
          lat: from.latitude,
          lng: from.longitude,
          until: until,
        );
    final share = _Share(chatId: chatId, messageId: messageId, uid: uid, until: until);
    _shares[messageId] = share;
    await _write(share, from, force: true);
    _arm(share);
    await _save();
    _listen();
    _publish();
  }

  /// Stop one share now (the card turns into "Live location ended").
  Future<void> stop(String chatId, String messageId) async {
    final share = _shares.remove(messageId);
    share?.timer?.cancel();
    _publish();
    await _save();
    if (_shares.isEmpty) await _stopListening();
    try {
      await _doc(chatId, messageId).set({
        'uid': share?.uid ?? _ref.read(currentUidProvider),
        'lat': _last?.latitude ?? share?.lastLat ?? 0,
        'lng': _last?.longitude ?? share?.lastLng ?? 0,
        'until': Timestamp.fromDate(DateTime.now()),
        'stopped': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('[live] stop failed: $e');
    }
  }

  /// After sign-in: carry on with shares that have not ended yet.
  Future<void> resume(String uid) async {
    final raw = _ref.read(sharedPrefsProvider).getString(_prefsKey);
    if (raw == null) return;
    try {
      for (final e in jsonDecode(raw) as List) {
        final m = Map<String, dynamic>.from(e as Map);
        final until = DateTime.fromMillisecondsSinceEpoch(m['until'] as int);
        if (m['uid'] != uid || !until.isAfter(DateTime.now())) continue;
        final share = _Share(chatId: m['chatId'] as String, messageId: m['messageId'] as String, uid: uid, until: until);
        _shares[share.messageId] = share;
        _arm(share);
      }
    } catch (_) {}
    await _save();
    if (_shares.isNotEmpty) _listen();
    _publish();
  }

  void _arm(_Share s) {
    s.timer?.cancel();
    s.timer = Timer(s.until.difference(DateTime.now()), () => stop(s.chatId, s.messageId));
  }

  void _listen() {
    if (_positions != null) return;
    _positions = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
    ).listen((p) {
      _last = p;
      for (final s in _shares.values.toList()) {
        unawaited(_write(s, p));
      }
    }, onError: (Object e) => debugPrint('[live] position stream: $e'));
  }

  Future<void> _stopListening() async {
    await _positions?.cancel();
    _positions = null;
  }

  Future<void> _write(_Share s, Position p, {bool force = false}) async {
    final now = DateTime.now();
    if (!force && s.lastAt != null) {
      final moved = s.lastLat == null
          ? double.infinity
          : Geolocator.distanceBetween(s.lastLat!, s.lastLng!, p.latitude, p.longitude);
      if (now.difference(s.lastAt!) < minInterval) return;
      // Standing still: a heartbeat every 30 s keeps "updated just now" true.
      if (moved < minMetres && now.difference(s.lastAt!) < const Duration(seconds: 30)) return;
    }
    s
      ..lastAt = now
      ..lastLat = p.latitude
      ..lastLng = p.longitude;
    try {
      await _doc(s.chatId, s.messageId).set({
        'uid': s.uid,
        'lat': p.latitude,
        'lng': p.longitude,
        'accuracy': p.accuracy,
        'heading': p.heading,
        'speed': p.speed,
        'until': Timestamp.fromDate(s.until),
        'stopped': false,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('[live] update failed: $e');
    }
  }

  Future<void> _save() async {
    await _ref.read(sharedPrefsProvider).setString(
          _prefsKey,
          jsonEncode([
            for (final s in _shares.values)
              {'chatId': s.chatId, 'messageId': s.messageId, 'uid': s.uid, 'until': s.until.millisecondsSinceEpoch},
          ]),
        );
  }

  void _publish() => sharing.value = {..._shares.keys};

  void dispose() {
    for (final s in _shares.values) {
      s.timer?.cancel();
    }
    unawaited(_stopListening());
  }
}

class _Share {
  _Share({required this.chatId, required this.messageId, required this.uid, required this.until});
  final String chatId;
  final String messageId;
  final String uid;
  final DateTime until;
  Timer? timer;
  DateTime? lastAt;
  double? lastLat;
  double? lastLng;
}

final liveLocationSharerProvider = Provider<LiveLocationSharer>((ref) {
  final s = LiveLocationSharer(ref);
  ref.onDispose(s.dispose);
  return s;
});
