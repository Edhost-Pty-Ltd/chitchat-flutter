import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../screens/location_picker_screen.dart' show osmPackageName, osmTiles;
import '../../../core/firebase/firebase_providers.dart';
import '../data/live_location.dart';
import '../screens/location_view_screen.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import 'trip_tile.dart';

/// Open a place in the phone's maps app (Apple Maps on iPhone and Mac,
/// Google Maps elsewhere), falling back to the browser.
Future<void> openInMaps({required double lat, required double lng, String? label}) async {
  final q = Uri.encodeComponent(label ?? '$lat,$lng');
  final apple = !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);
  final uri = apple
      ? Uri.parse('https://maps.apple.com/?ll=$lat,$lng&q=$q')
      : Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    await launchUrl(Uri.parse('https://www.openstreetmap.org/?mlat=$lat&mlon=$lng#map=17/$lat/$lng'));
  }
}

/// A shared place: a small map with the pin, then the name and address.
/// Tap opens it on the in-app map. Used by location messages and meetings.
class LocationCard extends StatelessWidget {
  const LocationCard({
    super.key,
    required this.lat,
    required this.lng,
    required this.name,
    this.address,
    this.width = 260,
    this.mapHeight = 140,
    this.fg,
    this.meta,
    this.senderId,
    this.onTap,
  });

  /// Who shared it (shown on the in-app map).
  final String? senderId;
  /// Instead of opening the in-app map.
  final VoidCallback? onTap;

  final double lat;
  final double lng;
  final String name;
  final String? address;
  final double width;
  final double mapHeight;
  /// Text colour inside a chat bubble.
  final Color? fg;
  /// Time and ticks (chat bubbles).
  final Widget? meta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = this.fg ?? theme.colorScheme.onSurface;
    final at = LatLng(lat, lng);
    final addr = (address ?? '').trim();
    return SizedBox(
      width: width,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap ??
              () => openLocationView(
                    context,
                    LocationViewScreen(lat: lat, lng: lng, name: name, address: address, senderId: senderId),
                  ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: mapHeight,
                child: IgnorePointer(
                  // A picture of the place: taps open the maps app instead.
                  child: FlutterMap(
                    options: MapOptions(
                      initialCenter: at,
                      initialZoom: 15.5,
                      interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                    ),
                    children: [
                      TileLayer(urlTemplate: osmTiles, userAgentPackageName: osmPackageName),
                      MarkerLayer(markers: [
                        Marker(
                          point: at,
                          width: 40,
                          height: 40,
                          alignment: Alignment.topCenter,
                          child: Icon(Icons.location_on_rounded, size: 40, color: theme.colorScheme.error, shadows: const [
                            Shadow(color: Colors.black38, blurRadius: 6, offset: Offset(0, 2)),
                          ]),
                        ),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.place_rounded, size: 18, color: fg.withValues(alpha: 0.8)),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14.5),
                    ),
                    if (addr.isNotEmpty && addr != name)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          addr,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: fg.withValues(alpha: 0.7), fontSize: 12.5, height: 1.3),
                        ),
                      ),
                  ]),
                ),
              ]),
            ),
            if (meta != null) Align(alignment: Alignment.bottomRight, child: meta),
          ]),
        ),
      ),
    );
  }
}


/// A live location in the chat: where the sharer is now on a small map,
/// "LIVE" while it lasts, and Stop sharing on my own. Tap: the in-app map.
class LiveLocationCard extends ConsumerWidget {
  const LiveLocationCard({
    super.key,
    required this.chatId,
    required this.messageId,
    required this.senderId,
    required this.lat,
    required this.lng,
    required this.until,
    this.fg,
  });

  final String chatId;
  final String messageId;
  final String senderId;
  final double lat;
  final double lng;
  final DateTime until;
  final Color? fg;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final fg = this.fg ?? theme.colorScheme.onSurface;
    final key = (chatId: chatId, messageId: messageId);
    final live = ref.watch(liveLocationProvider(key)).value;
    final at = live == null ? LatLng(lat, lng) : LatLng(live.lat, live.lng);
    final end = live?.until ?? until;
    final active = live == null ? end.isAfter(DateTime.now()) : live.active;
    final mine = senderId == ref.watch(currentUidProvider);
    final sharingHere = ref.watch(_sharingProvider).contains(messageId);
        const green = Color(0xFF22C55E);
    void open() => openLocationView(
          context,
          LocationViewScreen(lat: at.latitude, lng: at.longitude, name: 'Live location', senderId: senderId, live: key),
        );
    // A trip (live location with a destination): the ride-app style tile.
    if (live != null && live.isTrip) {
      final path = ref.watch(tripPathProvider(key)).value ?? const TripPath();
      return SizedBox(
        width: 284,
        child: GestureDetector(
          onTap: open,
          child: TripTile(
            trip: live,
            name: ref.watch(displayNameProvider(senderId)) ?? 'Contact',
            photoPath: ref.watch(userProfileProvider(senderId)).value?.photoPath,
            mine: mine,
            onStop: mine && active && sharingHere ? () => ref.read(liveLocationSharerProvider).stop(chatId, messageId) : null,
            map: IgnorePointer(
              child: FlutterMap(
                key: ValueKey('trip-${at.latitude.toStringAsFixed(4)},${at.longitude.toStringAsFixed(4)}'),
                options: MapOptions(
                  initialCameraFit: CameraFit.bounds(
                    bounds: LatLngBounds.fromPoints([at, live.dest!.point, ?live.origin]),
                    padding: const EdgeInsets.all(24),
                    maxZoom: 16,
                  ),
                  interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                ),
                children: [
                  TileLayer(urlTemplate: osmTiles, userAgentPackageName: osmPackageName),
                  PolylineLayer(polylines: [
                    if (path.route.length > 1 && live.active)
                      Polyline(points: path.route, strokeWidth: 4, color: const Color(0xFF111418).withValues(alpha: 0.55),
                          pattern: StrokePattern.dashed(segments: const [10, 7])),
                    if (path.trail.length > 1)
                      Polyline(points: [...path.trail, at], strokeWidth: 5, color: tripGreen, borderStrokeWidth: 1.5, borderColor: Colors.white),
                  ]),
                  MarkerLayer(markers: [
                    Marker(
                      point: live.dest!.point,
                      width: 30,
                      height: 30,
                      alignment: Alignment.topCenter,
                      child: const Icon(Icons.flag_circle_rounded, size: 30, color: Color(0xFFE5484D)),
                    ),
                    Marker(
                      point: at,
                      width: 22,
                      height: 22,
                      child: Container(
                        decoration: BoxDecoration(
                          color: live.active ? tripGreen : Colors.grey,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
                        ),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: 260,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => openLocationView(
            context,
            LocationViewScreen(lat: at.latitude, lng: at.longitude, name: 'Live location', senderId: senderId, live: key),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 140,
                child: Stack(children: [
                  IgnorePointer(
                    child: FlutterMap(
                      // A new map for each new position keeps the dot centred.
                      key: ValueKey('${at.latitude.toStringAsFixed(5)},${at.longitude.toStringAsFixed(5)}'),
                      options: MapOptions(
                        initialCenter: at,
                        initialZoom: 15.5,
                        interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
                      ),
                      children: [
                        TileLayer(urlTemplate: osmTiles, userAgentPackageName: osmPackageName),
                        MarkerLayer(markers: [
                          Marker(
                            point: at,
                            width: 26,
                            height: 26,
                            child: Container(
                              decoration: BoxDecoration(
                                color: active ? green : Colors.grey,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 3),
                                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 6)],
                              ),
                            ),
                          ),
                        ]),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: active ? green : Colors.black54,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(active ? Icons.sensors_rounded : Icons.location_off_rounded, size: 13, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(active ? 'LIVE' : 'ENDED',
                            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                      ]),
                    ),
                  ),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
              child: Row(children: [
                Icon(Icons.share_location_rounded, size: 18, color: fg.withValues(alpha: 0.8)),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      live?.dest != null ? 'On the way to ${live!.dest!.name}' : 'Live location',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 14.5),
                    ),
                    Text(
                      _subtitle(live, active, end),
                      style: TextStyle(color: fg.withValues(alpha: 0.7), fontSize: 12.5),
                    ),
                    if (live != null && live.isTrip && !live.arrived && live.lateMinutes >= 2)
                      Text('${live.lateMinutes} min late',
                          style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 12, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ]),
            ),
            if (mine && active && sharingHere)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error, alignment: Alignment.centerLeft),
                onPressed: () => ref.read(liveLocationSharerProvider).stop(chatId, messageId),
                icon: const Icon(Icons.stop_circle_outlined, size: 18),
                label: const Text('Stop sharing'),
              ),
          ]),
        ),
      ),
    );
  }
}

String _subtitle(LiveLocation? live, bool active, DateTime end) {
  if (live != null && live.isTrip) {
    if (live.arrived) {
      final at = live.arrivedAt;
      return at == null ? 'Arrived' : 'Arrived ${DateFormat.jm().format(at)}';
    }
    if (active && live.eta != null) return 'Arrives ${DateFormat.jm().format(live.eta!)}';
  }
  return active ? 'Live until ${DateFormat.jm().format(end)}' : 'Live location ended';
}

/// The message ids I am sharing my live location in right now.
final _sharingProvider = Provider.autoDispose<Set<String>>((ref) {
  final n = ref.watch(liveLocationSharerProvider).sharing;
  void update() => ref.invalidateSelf();
  n.addListener(update);
  ref.onDispose(() => n.removeListener(update));
  return n.value;
});
