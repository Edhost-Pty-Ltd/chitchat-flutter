import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/avatar.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/live_location.dart';
import '../widgets/trip_tile.dart';
import '../widgets/location_card.dart' show openInMaps;
import 'location_picker_screen.dart' show osmPackageName, osmTiles;

/// Open a shared place or live location on the in-app map: a modal on
/// desktop, a full screen on phones.
Future<void> openLocationView(BuildContext context, LocationViewScreen screen) {
  if (usesModalSheets(context)) return showModalScreen<void>(context, screen);
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => screen),
  );
}

/// The in-app map for a location message or a meeting place. For a live
/// location ([live] set) the sharer's marker moves as they do; my own
/// position shows as a blue dot when location access is already allowed.
class LocationViewScreen extends ConsumerStatefulWidget {
  const LocationViewScreen({
    super.key,
    required this.lat,
    required this.lng,
    required this.name,
    this.address,
    this.senderId,
    this.live,
  });

  final double lat;
  final double lng;
  final String name;
  final String? address;
  /// Who shared it (their photo marks a live location).
  final String? senderId;
  final LiveKey? live;

  @override
  ConsumerState<LocationViewScreen> createState() => _LocationViewScreenState();
}

class _LocationViewScreenState extends ConsumerState<LocationViewScreen> {
  final _map = MapController();
  StreamSubscription<Position>? _mine;
  Position? _me;
  bool _follow = true;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _watchMe();
    // "Updated 12 s ago" and the end time stay current.
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  /// My blue dot, only if I already allowed location (no prompt just to look).
  Future<void> _watchMe() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm != LocationPermission.always && perm != LocationPermission.whileInUse) return;
      _mine = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
      ).listen((p) {
        if (mounted) setState(() => _me = p);
      }, onError: (_) {});
    } catch (_) {}
  }

  @override
  void dispose() {
    _tick?.cancel();
    _mine?.cancel();
    super.dispose();
  }

  String _ago(DateTime? t) {
    if (t == null) return 'Updating…';
    final s = DateTime.now().difference(t).inSeconds;
    if (s < 10) return 'Updated just now';
    if (s < 60) return 'Updated $s s ago';
    final m = s ~/ 60;
    return m < 60 ? 'Updated $m min ago' : 'Updated ${DateFormat.jm().format(t)}';
  }

  String? _distance(LatLng to) {
    final me = _me;
    if (me == null) return null;
    final m = Geolocator.distanceBetween(me.latitude, me.longitude, to.latitude, to.longitude);
    return m < 1000 ? '${m.round()} m away' : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km away';
  }

  void _fitBoth(LatLng them) {
    final me = _me;
    if (me == null) {
      _map.move(them, 16);
      return;
    }
    _map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints([them, LatLng(me.latitude, me.longitude)]),
      padding: const EdgeInsets.all(70),
      maxZoom: 17,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final panel = dark ? const Color(0xFF16181D) : Colors.white;
    final liveKey = widget.live;
    final live = liveKey == null ? null : ref.watch(liveLocationProvider(liveKey)).value;
    final isLive = liveKey != null;
    final active = live?.active ?? isLive;
    final point = live != null ? LatLng(live.lat, live.lng) : LatLng(widget.lat, widget.lng);
    final me = ref.watch(currentUidProvider);
    final mine = widget.senderId != null && widget.senderId == me;
    final sharer = widget.senderId == null ? null : ref.watch(displayNameProvider(widget.senderId!));
    final photo = widget.senderId == null ? null : ref.watch(userProfileProvider(widget.senderId!)).value?.photoPath;
    final trip = live?.isTrip == true ? live : null;
    final path = trip == null || liveKey == null ? const TripPath() : (ref.watch(tripPathProvider(liveKey)).value ?? const TripPath());
    final dest = trip?.dest;
    // Follow the sharer as they move (until I pan the map myself).
    if (isLive && live != null && _follow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _follow) _map.move(point, _map.camera.zoom);
      });
    }

    final title = isLive
        ? (dest != null
            ? (mine ? 'Your trip to ${dest.name}' : '${sharer ?? 'Their'} trip to ${dest.name}')
            : (mine ? 'Your live location' : '${sharer ?? 'Live'} location'))
        : widget.name;
    final distance = _distance(point);

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Directions',
            icon: const Icon(Icons.directions_outlined),
            onPressed: () => openInMaps(lat: point.latitude, lng: point.longitude, label: widget.name),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: Stack(children: [
            FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: point,
                initialZoom: 16,
                onPositionChanged: (_, hasGesture) {
                  if (hasGesture && _follow) setState(() => _follow = false);
                },
              ),
              children: [
                TileLayer(urlTemplate: osmTiles, userAgentPackageName: osmPackageName),
                if (trip != null)
                  PolylineLayer(polylines: [
                    // The road still ahead (dashed), then where they went.
                    if (path.route.length > 1 && active)
                      Polyline(
                        points: path.route,
                        strokeWidth: 5,
                        color: scheme.primary.withValues(alpha: 0.75),
                        pattern: StrokePattern.dashed(segments: const [12, 8]),
                      ),
                    if (path.trail.length > 1)
                      Polyline(
                        points: [...path.trail, point],
                        strokeWidth: 6,
                        color: const Color(0xFF22C55E),
                        borderStrokeWidth: 2,
                        borderColor: Colors.white,
                      ),
                  ]),
                MarkerLayer(markers: [
                  if (trip?.origin != null)
                    Marker(
                      point: trip!.origin!,
                      width: 22,
                      height: 22,
                      child: Tooltip(
                        message: 'Started here',
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFF22C55E), width: 5),
                            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
                          ),
                        ),
                      ),
                    ),
                  if (dest != null)
                    Marker(
                      point: dest.point,
                      width: 46,
                      height: 46,
                      alignment: Alignment.topCenter,
                      child: Tooltip(
                        message: dest.name,
                        child: Icon(Icons.flag_circle_rounded, size: 46, color: scheme.error, shadows: const [
                          Shadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3)),
                        ]),
                      ),
                    ),
                  if (_me != null)
                    Marker(
                      point: LatLng(_me!.latitude, _me!.longitude),
                      width: 22,
                      height: 22,
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF2F80ED),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6)],
                        ),
                      ),
                    ),
                  Marker(
                    point: point,
                    width: isLive ? 64 : 48,
                    height: isLive ? 64 : 48,
                    alignment: isLive ? Alignment.center : Alignment.topCenter,
                    child: isLive
                        ? _LiveMarker(active: active, name: sharer ?? '', photoPath: photo)
                        : Icon(Icons.location_on_rounded, size: 48, color: scheme.error, shadows: const [
                            Shadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3)),
                          ]),
                  ),
                ]),
                SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
              ],
            ),
            Positioned(
              right: 14,
              bottom: 14,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (trip != null) ...[
                  FloatingActionButton.small(
                    heroTag: 'fit-trip',
                    tooltip: 'Show the whole trip',
                    backgroundColor: panel,
                    foregroundColor: scheme.onSurface,
                    onPressed: () {
                      setState(() => _follow = false);
                      _fitTrip(trip, path, point);
                    },
                    child: const Icon(Icons.route_rounded),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_me != null)
                  FloatingActionButton.small(
                    heroTag: 'fit-both',
                    tooltip: 'Show both of us',
                    backgroundColor: panel,
                    foregroundColor: scheme.onSurface,
                    onPressed: () {
                      setState(() => _follow = false);
                      _fitBoth(point);
                    },
                    child: const Icon(Icons.zoom_out_map_rounded),
                  ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'center-them',
                  tooltip: isLive ? 'Follow' : 'Centre',
                  backgroundColor: panel,
                  foregroundColor: scheme.primary,
                  onPressed: () {
                    setState(() => _follow = true);
                    _map.move(point, 16);
                  },
                  child: const Icon(Icons.my_location_rounded),
                ),
              ]),
            ),
          ]),
        ),
        Material(
          color: panel,
          elevation: 8,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: isLive
                  ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (trip != null) ...[
                        TripTile(trip: trip, name: sharer ?? 'Contact', photoPath: photo, mine: mine),
                        const SizedBox(height: 12),
                      ],
                      _liveInfo(live, active, mine, distance, scheme),
                    ])
                  : _placeInfo(distance, scheme),
            ),
          ),
        ),
      ]),
    );
  }

  void _fitTrip(LiveLocation trip, TripPath path, LatLng now) {
    final pts = <LatLng>[now, ?trip.origin, ?trip.dest?.point, ...path.trail, ...path.route];
    _map.fitCamera(CameraFit.bounds(
      bounds: LatLngBounds.fromPoints(pts),
      padding: const EdgeInsets.all(60),
      maxZoom: 17,
    ));
  }

  Widget _placeInfo(String? distance, ColorScheme scheme) {
    final addr = (widget.address ?? '').trim();
    return Row(children: [
      CircleAvatar(backgroundColor: scheme.error, child: const Icon(Icons.location_on_rounded, color: Colors.white)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          if (addr.isNotEmpty && addr != widget.name)
            Text(addr, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
          if (distance != null) Text(distance, style: TextStyle(color: scheme.primary, fontSize: 12.5, fontWeight: FontWeight.w600)),
        ]),
      ),
    ]);
  }

  Widget _liveInfo(LiveLocation? live, bool active, bool mine, String? distance, ColorScheme scheme) {
    final until = live?.until;
    final status = !active
        ? (live?.arrived == true ? 'Arrived, sharing ended' : 'Live location ended')
        : [
            _ago(live?.updatedAt),
            if (until != null) 'until ${DateFormat.jm().format(until)}',
          ].join(' · ');
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        _PulseDot(active: active),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(active ? 'Sharing live location' : (live?.arrived == true ? 'Arrived' : 'Live location ended'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text(status, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13)),
            if (distance != null && !mine)
              Text(distance, style: TextStyle(color: scheme.primary, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
      if (mine && active && widget.live != null) ...[
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: Colors.white),
          onPressed: () async {
            await ref.read(liveLocationSharerProvider).stop(widget.live!.chatId, widget.live!.messageId);
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.stop_circle_outlined),
          label: const Text('Stop sharing'),
        ),
      ],
    ]);
  }
}

/// The sharer on the map: their photo with a pulsing ring while live.
class _LiveMarker extends StatefulWidget {
  const _LiveMarker({required this.active, required this.name, this.photoPath});
  final bool active;
  final String name;
  final String? photoPath;

  @override
  State<_LiveMarker> createState() => _LiveMarkerState();
}

class _LiveMarkerState extends State<_LiveMarker> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF22C55E);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Stack(alignment: Alignment.center, children: [
        if (widget.active)
          Container(
            width: 34 + 30 * _c.value,
            height: 34 + 30 * _c.value,
            decoration: BoxDecoration(shape: BoxShape.circle, color: green.withValues(alpha: 0.35 * (1 - _c.value))),
          ),
        child!,
      ]),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.active ? green : Colors.grey,
          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: Avatar(name: widget.name, photoPath: widget.photoPath, size: 36),
      ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.active});
  final bool active;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colour = widget.active ? const Color(0xFF22C55E) : Colors.grey;
    return FadeTransition(
      opacity: widget.active ? Tween(begin: 0.35, end: 1.0).animate(_c) : const AlwaysStoppedAnimation(1),
      child: Container(width: 14, height: 14, decoration: BoxDecoration(color: colour, shape: BoxShape.circle)),
    );
  }
}
