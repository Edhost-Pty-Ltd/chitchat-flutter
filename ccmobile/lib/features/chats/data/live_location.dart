import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/local_prefs.dart';
import 'chat_repository.dart';
import 'trip_route.dart';
import 'trip_notifications.dart';
import 'trip_live_activity.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Where a live location is heading (optional).
class TripDestination {
  const TripDestination({
    required this.lat,
    required this.lng,
    required this.name,
  });
  final double lat;
  final double lng;
  final String name;

  LatLng get point => LatLng(lat, lng);

  Map<String, dynamic> toMap() => {'lat': lat, 'lng': lng, 'name': name};

  static TripDestination? fromMap(Object? m) {
    if (m is! Map) return null;
    final lat = (m['lat'] as num?)?.toDouble();
    final lng = (m['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return TripDestination(
      lat: lat,
      lng: lng,
      name: (m['name'] as String?)?.trim().isNotEmpty == true
          ? m['name'] as String
          : 'Destination',
    );
  }
}

/// Where someone sharing their live location is now:
/// chats/{chatId}/live/{messageId} (firestore.rules: only they write it).
/// With a destination it is a trip: start point, ETA and arrival too.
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
    this.origin,
    this.dest,
    this.mode = TravelMode.car,
    this.eta,
    this.etaFirst,
        this.remainM,
    this.totalM,
    this.arrived = false,
    this.arrivedAt,
  });
  final String uid;
  final double lat;
  final double lng;
  final double? accuracy;
  final double? heading;
  final DateTime? updatedAt;
  final DateTime until;
  final bool stopped;
  final LatLng? origin;
  final TripDestination? dest;
  final TravelMode mode;

  /// Current estimate of arrival (the sharer's phone keeps it up to date).
  final DateTime? eta;

  /// The first estimate, when sharing started: "late" is measured from it.
  final DateTime? etaFirst;
    final double? remainM;

  /// Route length when the trip started (for the progress bar).
  final double? totalM;
  final bool arrived;
  final DateTime? arrivedAt;

  bool get active => !stopped && !arrived && until.isAfter(DateTime.now());
    bool get isTrip => dest != null;

  /// 0 at the start, 1 at the destination.
  double get progress {
    if (arrived) return 1;
    final total = totalM;
    final left = remainM;
    if (total == null || left == null || total <= 0) return 0;
    return (1 - left / total).clamp(0.0, 1.0);
  }

  /// Minutes behind the first estimate (0 when on time).
  int get lateMinutes {
    final first = etaFirst;
    final now = arrived ? arrivedAt : eta;
    if (first == null || now == null) return 0;
    return math.max(0, (now.difference(first).inSeconds / 60).round());
  }

  static LiveLocation? fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    if (m == null) return null;
    final lat = (m['lat'] as num?)?.toDouble();
    final lng = (m['lng'] as num?)?.toDouble();
    final until = m['until'];
    if (lat == null || lng == null || until is! Timestamp) return null;
    DateTime? ts(Object? v) => v is Timestamp ? v.toDate() : null;
    final o = m['origin'];
    final oLat = o is Map ? (o['lat'] as num?)?.toDouble() : null;
    final oLng = o is Map ? (o['lng'] as num?)?.toDouble() : null;
    return LiveLocation(
      uid: m['uid'] as String? ?? '',
      lat: lat,
      lng: lng,
      accuracy: (m['accuracy'] as num?)?.toDouble(),
      heading: (m['heading'] as num?)?.toDouble(),
      updatedAt: ts(m['updatedAt']),
      until: until.toDate(),
      stopped: m['stopped'] == true,
      origin: oLat != null && oLng != null ? LatLng(oLat, oLng) : null,
      dest: TripDestination.fromMap(m['dest']),
      mode: TravelMode.fromId(m['mode'] as String?),
      eta: ts(m['eta']),
      etaFirst: ts(m['etaFirst']),
            remainM: (m['remainM'] as num?)?.toDouble(),
      totalM: (m['totalM'] as num?)?.toDouble(),
      arrived: m['arrived'] == true,
      arrivedAt: ts(m['arrivedAt']),
    );
  }
}

/// The path of a trip: where they went ([trail]) and the road still ahead
/// ([route]). chats/{chatId}/live/{messageId}/path/trip, written less often
/// than the position so the live document stays small.
class TripPath {
  const TripPath({this.trail = const [], this.route = const []});
  final List<LatLng> trail;
  final List<LatLng> route;

  static List<LatLng> _pts(Object? v) => [
    if (v is List)
      for (final p in v)
        if (p is Map && p['a'] is num && p['o'] is num)
          LatLng((p['a'] as num).toDouble(), (p['o'] as num).toDouble()),
  ];

  static TripPath fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data();
    if (m == null) return const TripPath();
    return TripPath(trail: _pts(m['trail']), route: _pts(m['route']));
  }
}

List<Map<String, double>> _encode(List<LatLng> pts) => [
  for (final p in pts) {'a': p.latitude, 'o': p.longitude},
];

typedef LiveKey = ({String chatId, String messageId});

/// The live position for one live-location message, as it moves.
final liveLocationProvider = StreamProvider.autoDispose
    .family<LiveLocation?, LiveKey>((ref, k) {
      return ref
          .watch(firestoreProvider)
          .collection('chats')
          .doc(k.chatId)
          .collection('live')
          .doc(k.messageId)
          .snapshots()
          .map(LiveLocation.fromDoc);
    });

/// The trail and remaining route of a trip.
final tripPathProvider = StreamProvider.autoDispose.family<TripPath, LiveKey>((
  ref,
  k,
) {
  return ref
      .watch(firestoreProvider)
      .collection('chats')
      .doc(k.chatId)
      .collection('live')
      .doc(k.messageId)
      .collection('path')
      .doc('trip')
      .snapshots()
      .map(TripPath.fromDoc);
});

/// My live-location shares: one position stream for all of them, written to
/// each share's live document (when I moved, at most every few seconds),
/// stopped when its time is up or I stop it. Shares survive an app restart
/// until they end.
///
/// Background: updates carry on with the screen off or in another app. On
/// Android through geolocator's foreground service (an ongoing "Sharing your
/// live location" notification), on iOS through the location background mode
/// (the blue location indicator). Both start while the app is open, so the
/// "while using the app" permission is enough.
///
/// With a destination the share is a trip: the ETA is worked out again as I
/// move, the path I took is recorded, and it ends by itself when I arrive.
class LiveLocationSharer {
  LiveLocationSharer(this._ref);
  final Ref _ref;
  static const _prefsKey = 'live_location_shares_v1';
  static const minInterval = Duration(seconds: 4);
  static const minMetres = 10.0;

  /// Close enough to the destination to count as arrived.
  static const arriveMetres = 60.0;

  /// New route and ETA at most this often, or after moving [rerouteMetres].
  static const rerouteEvery = Duration(seconds: 60);
  static const rerouteMetres = 300.0;

  /// A trail point every 25 m; at most 700 are kept (older ones thinned).
  static const trailMetres = 25.0;
  static const maxTrail = 700;

  final _shares = <String, _Share>{}; // by messageId
  StreamSubscription<Position>? _positions;
  Position? _last;

  /// Which messages I am sharing right now (cards show "Stop sharing").
  final sharing = ValueNotifier<Set<String>>(const {});

  FirebaseFirestore get _db => _ref.read(firestoreProvider);
  DocumentReference<Map<String, dynamic>> _doc(
    String chatId,
    String messageId,
  ) => _db.collection('chats').doc(chatId).collection('live').doc(messageId);
  DocumentReference<Map<String, dynamic>> _pathDoc(
    String chatId,
    String messageId,
  ) => _doc(chatId, messageId).collection('path').doc('trip');

  /// Start sharing in [chatId] for [duration]: posts the live-location card.
  /// With [destination] it becomes a trip with an ETA.
  Future<void> start({
    required String chatId,
    required String uid,
    required Duration duration,
    required Position from,
    TripDestination? destination,
    TravelMode mode = TravelMode.car,
  }) async {
    final startedAt = DateTime.now();
    var until = startedAt.add(duration);
    TripRoute? route;
    if (destination != null) {
      route = await TripRouter.instance.route(
        LatLng(from.latitude, from.longitude),
        destination.point,
        mode,
      );
      // Keep sharing until a while after the expected arrival (max 8 h).
      final needed = startedAt.add(
        route.duration + const Duration(minutes: 30),
      );
      if (needed.isAfter(until)) {
        final cap = startedAt.add(const Duration(hours: 8));
        until = needed.isAfter(cap) ? cap : needed;
      }
    }
    final messageId = await _ref
        .read(chatRepositoryProvider)
        .sendLiveLocation(
          chatId,
          uid,
          lat: from.latitude,
          lng: from.longitude,
          until: until,
          destination: destination,
        );
    final share = _Share(
      chatId: chatId,
      messageId: messageId,
      uid: uid,
      until: until,
    );
    if (destination != null && route != null) {
      final eta = startedAt.add(route.duration);
      share
        ..dest = destination
        ..mode = mode
        ..origin = LatLng(from.latitude, from.longitude)
        ..eta = eta
        ..etaFirst = eta
        ..remainM = route.distanceM
        ..totalM = route.distanceM
        ..route = route.points
        ..routedAt = startedAt
        ..routedLat = from.latitude
        ..routedLng = from.longitude
        ..trail = [LatLng(from.latitude, from.longitude)];
    }
    _shares[messageId] = share;
    await _write(share, from, force: true);
    if (share.dest != null) await _writePath(share, force: true);
        _arm(share);
    await _save();
    await _relisten();
    _publish();
  }

  /// Stop one share now (the card turns into "Live location ended").
  Future<void> stop(
    String chatId,
    String messageId, {
    bool arrived = false,
  }) async {
        final share = _shares.remove(messageId);
    share?.timer?.cancel();
    if (share != null) unawaited(_notifyTrip(share, state: arrived ? 'arrived' : 'ended', force: true));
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
        if (arrived) 'arrived': true,
        if (arrived) 'arrivedAt': Timestamp.fromDate(DateTime.now()),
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
        final share = _Share(
          chatId: m['chatId'] as String,
          messageId: m['messageId'] as String,
          uid: uid,
          until: until,
        );
        await _restoreTrip(share);
        _shares[share.messageId] = share;
        _arm(share);
      }
    } catch (_) {}
    await _save();
    if (_shares.isNotEmpty) _listen();
    _publish();
  }

  /// A trip carries on after a restart: read it back from Firestore.
  Future<void> _restoreTrip(_Share s) async {
    try {
      final live = LiveLocation.fromDoc(
        await _doc(s.chatId, s.messageId).get(),
      );
      if (live == null || live.dest == null) return;
      final path = TripPath.fromDoc(
        await _pathDoc(s.chatId, s.messageId).get(),
      );
      s
        ..dest = live.dest
        ..mode = live.mode
        ..origin = live.origin
        ..eta = live.eta
        ..etaFirst = live.etaFirst
        ..remainM = live.remainM
        ..totalM = live.totalM
        ..trail = [...path.trail]
        ..route = path.route;
    } catch (e) {
      debugPrint('[live] restore trip failed: $e');
    }
  }

  void _arm(_Share s) {
    s.timer?.cancel();
    s.timer = Timer(
      s.until.difference(DateTime.now()),
      () => stop(s.chatId, s.messageId),
    );
  }

    /// Position settings that keep working in the background.
  LocationSettings _settings() {
    final trip = _shares.values.where((s) => s.dest != null).firstOrNull;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
        intervalDuration: minInterval,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: trip != null ? 'On the way to ${trip.dest!.name}' : 'Sharing your live location',
          notificationText: _shares.length > 1
              ? 'Shared in ${_shares.length} chats. Open ChitChat to stop sharing.'
              : 'Your chat sees where you are. Open ChitChat to stop sharing.',
          notificationChannelName: 'Live location',
          notificationIcon: const AndroidResource(name: 'ic_notification', defType: 'drawable'),
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS)) {
      return AppleSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,
        activityType: trip?.mode == TravelMode.foot ? ActivityType.fitness : ActivityType.automotiveNavigation,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    }
    return const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5);
  }

  /// Start again with fresh settings (the notification names the new trip).
  Future<void> _relisten() async {
    await _stopListening();
    _listen();
  }

  void _listen() {
    if (_positions != null) return;
    _positions = Geolocator.getPositionStream(locationSettings: _settings()).listen((p) {
          _last = p;
          for (final s in _shares.values.toList()) {
            unawaited(_onPosition(s, p));
          }
        }, onError: (Object e) => debugPrint('[live] position stream: $e'));
  }

  Future<void> _stopListening() async {
    await _positions?.cancel();
    _positions = null;
  }

  Future<void> _onPosition(_Share s, Position p) async {
    final dest = s.dest;
    if (dest != null) {
      final here = LatLng(p.latitude, p.longitude);
      final toGo = Geolocator.distanceBetween(
        p.latitude,
        p.longitude,
        dest.lat,
        dest.lng,
      );
      if (toGo <= math.max(arriveMetres, p.accuracy)) {
        _addTrail(s, here, always: true);
        await _writePath(s, force: true);
        await stop(s.chatId, s.messageId, arrived: true);
        return;
      }
      _addTrail(s, here);
      await _maybeReroute(s, p);
    }
        await _write(s, p);
    if (dest != null) {
      await _writePath(s);
      await _notifyTrip(s);
    }
  }

  void _addTrail(_Share s, LatLng here, {bool always = false}) {
    final last = s.trail.isEmpty ? null : s.trail.last;
    if (!always &&
        last != null &&
        Geolocator.distanceBetween(
              last.latitude,
              last.longitude,
              here.latitude,
              here.longitude,
            ) <
            trailMetres) {
      return;
    }
    s.trail.add(here);
    if (s.trail.length > maxTrail) {
      // Thin the older half, keep the recent path detailed.
      final half = s.trail.length ~/ 2;
      s.trail = [
        for (var i = 0; i < half; i += 2) s.trail[i],
        ...s.trail.sublist(half),
      ];
    }
    s.pathDirty = true;
  }

  Future<void> _maybeReroute(_Share s, Position p) async {
    final dest = s.dest!;
    final now = DateTime.now();
    final moved = s.routedLat == null
        ? double.infinity
        : Geolocator.distanceBetween(
            s.routedLat!,
            s.routedLng!,
            p.latitude,
            p.longitude,
          );
    if (s.routedAt != null &&
        now.difference(s.routedAt!) < rerouteEvery &&
        moved < rerouteMetres) {
      return;
    }
    if (s.routing) return;
    s.routing = true;
    s
      ..routedAt = now
      ..routedLat = p.latitude
      ..routedLng = p.longitude;
    try {
      final here = LatLng(p.latitude, p.longitude);
      var r = await TripRouter.instance.route(here, dest.point, s.mode);
      if (r.estimated) {
        r = TripRouter.instance.estimate(
          here,
          dest.point,
          s.mode,
          speedMs: p.speed,
        );
      }
      s
        ..eta = DateTime.now().add(r.duration)
        ..remainM = r.distanceM;
      if (r.points.isNotEmpty) {
        s.route = r.points;
        s.pathDirty = true;
      }
    } finally {
      s.routing = false;
    }
  }

  Future<void> _write(_Share s, Position p, {bool force = false}) async {
    final now = DateTime.now();
    if (!force && s.lastAt != null) {
      final moved = s.lastLat == null
          ? double.infinity
          : Geolocator.distanceBetween(
              s.lastLat!,
              s.lastLng!,
              p.latitude,
              p.longitude,
            );
      if (now.difference(s.lastAt!) < minInterval) return;
      // Standing still: a heartbeat every 30 s keeps "updated just now" true.
      if (moved < minMetres &&
          now.difference(s.lastAt!) < const Duration(seconds: 30)) {
        return;
      }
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
        if (s.dest != null) ...{
          'dest': s.dest!.toMap(),
          'mode': s.mode.id,
          if (s.origin != null)
            'origin': {'lat': s.origin!.latitude, 'lng': s.origin!.longitude},
          if (s.eta != null) 'eta': Timestamp.fromDate(s.eta!),
          if (s.etaFirst != null) 'etaFirst': Timestamp.fromDate(s.etaFirst!),
          if (s.remainM != null) 'remainM': s.remainM,
          if (s.totalM != null) 'totalM': s.totalM,
          'arrived': false,
        },
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('[live] update failed: $e');
    }
  }

    /// Android: my own trip on the lock screen (at most every 15 s).
    Future<void> _notifyTrip(_Share s, {String state = 'active', bool force = false}) async {
    if (!(TripNotifications.supported || TripLiveActivity.supported) || s.dest == null) return;
    final now = DateTime.now();
    if (!force && s.notifiedAt != null && now.difference(s.notifiedAt!) < const Duration(seconds: 15)) return;
    s.notifiedAt = now;
    final total = s.totalM;
    final left = s.remainM;
    final progress = state == 'arrived'
        ? 100
        : (total != null && left != null && total > 0 ? ((1 - left / total) * 100).round().clamp(0, 100) : 0);
        if (TripLiveActivity.supported) {
      final data = <String, Object?>{
        'tripId': TripLiveActivity.idFor(s.chatId, s.messageId),
        'who': 'You',
        'destName': s.dest!.name,
        'mode': s.mode.id,
        'eta': s.eta?.millisecondsSinceEpoch ?? 0,
        'etaFirst': s.etaFirst?.millisecondsSinceEpoch ?? 0,
        'remainM': left ?? 0,
        'progress': progress,
        'state': state,
      };
      await (state == 'active' ? TripLiveActivity.upsert(data) : TripLiveActivity.end(data));
      return;
    }
    try {
      await TripNotifications.show(FlutterLocalNotificationsPlugin(), {
        'chatId': s.chatId,
        'messageId': s.messageId,
        'state': state,
        'who': 'You',
        'destName': s.dest!.name,
        if (s.eta != null) 'eta': '${s.eta!.millisecondsSinceEpoch}',
        if (s.etaFirst != null) 'etaFirst': '${s.etaFirst!.millisecondsSinceEpoch}',
        if (left != null) 'remainM': '$left',
        'progress': '$progress',
        'mode': s.mode.id,
      });
    } catch (e) {
      debugPrint('[live] trip notification failed: $e');
    }
  }

  /// The trail and route, at most every 15 s (they change slowly).
  Future<void> _writePath(_Share s, {bool force = false}) async {
    final now = DateTime.now();
    if (!force &&
        (!s.pathDirty ||
            (s.pathAt != null &&
                now.difference(s.pathAt!) < const Duration(seconds: 15)))) {
      return;
    }
    s
      ..pathDirty = false
      ..pathAt = now;
    try {
      await _pathDoc(s.chatId, s.messageId).set({
        'trail': _encode(s.trail),
        'route': _encode(s.route),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('[live] path update failed: $e');
    }
  }

  Future<void> _save() async {
    await _ref
        .read(sharedPrefsProvider)
        .setString(
          _prefsKey,
          jsonEncode([
            for (final s in _shares.values)
              {
                'chatId': s.chatId,
                'messageId': s.messageId,
                'uid': s.uid,
                'until': s.until.millisecondsSinceEpoch,
              },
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
  _Share({
    required this.chatId,
    required this.messageId,
    required this.uid,
    required this.until,
  });
  final String chatId;
  final String messageId;
  final String uid;
  final DateTime until;
  Timer? timer;
  DateTime? lastAt;
  double? lastLat;
  double? lastLng;

  // Trip (set when there is a destination).
  TripDestination? dest;
  TravelMode mode = TravelMode.car;
  LatLng? origin;
  DateTime? eta;
  DateTime? etaFirst;
    double? remainM;
  double? totalM;
  List<LatLng> trail = [];
  List<LatLng> route = const [];
    bool pathDirty = false;
  DateTime? notifiedAt;
  DateTime? pathAt;
  DateTime? routedAt;
  double? routedLat;
  double? routedLng;
  bool routing = false;
}

final liveLocationSharerProvider = Provider<LiveLocationSharer>((ref) {
  final s = LiveLocationSharer(ref);
  ref.onDispose(s.dispose);
  return s;
});
