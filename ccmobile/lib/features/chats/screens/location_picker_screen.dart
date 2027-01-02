import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../data/live_location.dart' show TripDestination;
import '../data/trip_route.dart' show TravelMode;

/// A place chosen in the location picker. [name] is short ("Sandton City"),
/// [address] the full line underneath.
typedef PickedPlace = ({String name, String address, double lat, double lng});

/// "Share live location" was chosen: for how long, starting from [from],
/// and optionally where to ([destination], travelling by [mode]).
class LiveShareChoice {
  const LiveShareChoice(this.duration, this.from, {this.destination, this.mode = TravelMode.car});
  final Duration duration;
  final Position from;
  final TripDestination? destination;
  final TravelMode mode;
}

/// OpenStreetMap: map tiles and place search / addresses (Nominatim). Both
/// ask apps to identify themselves; browsers send their own User-Agent.
const _userAgent = 'ChitChat/1.0 (+https://chitchat.app)';
const osmTiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const osmPackageName = 'com.edhost.chitchat';

/// Pick a place: a map with a pin in the middle (drag the map to move it),
/// my current location, and search. Used for "+" → Location in a chat and
/// for a meeting's place. Pops with a [PickedPlace].
class LocationPickerScreen extends StatefulWidget {
  const LocationPickerScreen({
    super.key,
    this.title = 'Send location',
    this.useLabel = 'Send this location',
    this.offerCurrent = true,
    this.currentLabel = 'Send your current location',
    this.offerLive = false,
    this.initial,
  });

  /// "Share live location" (chats): pops a [LiveShareChoice].
  final bool offerLive;

  /// The "where I am" row ("Send your current location", "Use where I am").
  final String currentLabel;

  final String title;

  /// The button for the pin ("Send this location", "Use this place").
  final String useLabel;

  /// "Send your current location" (chats); meetings pick a place instead.
  final bool offerCurrent;
  final LatLng? initial;

  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

class _LocationPickerScreenState extends State<LocationPickerScreen> {
  static const _fallback = LatLng(-26.2041, 28.0473); // Johannesburg

  final _map = MapController();
  final _query = TextEditingController();
  final _dio = Dio(
    BaseOptions(
      baseUrl: 'https://nominatim.openstreetmap.org',
      headers: {'Accept-Language': 'en', if (!kIsWeb) 'User-Agent': _userAgent},
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );

  Position? _me;
  String? _locError;
  bool _locating = true;

  LatLng _pin = _fallback;
  bool _moving = false;
  PickedPlace? _pinPlace;
  bool _resolving = false;
  Timer? _reverseDebounce;
  int _reverseSeq = 0;

  List<PickedPlace> _results = const [];
  bool _searching = false;
  String? _searchError;
  Timer? _searchDebounce;
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    if (widget.initial != null) _pin = widget.initial!;
    _locate(move: widget.initial == null);
    _reverse(_pin);
  }

  @override
  void dispose() {
    _reverseDebounce?.cancel();
    _searchDebounce?.cancel();
    _query.dispose();
    _dio.close(force: true);
    super.dispose();
  }

  // ── My location ───────────────────────────────────────────────────────────

  Future<void> _locate({bool move = true}) async {
    setState(() {
      _locating = true;
      _locError = null;
      _settingsFor = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw const _LocError(
          'Location is turned off on this device.',
          settings: _Settings.location,
        );
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.deniedForever) {
        throw const _LocError(
          'ChitChat is not allowed to use your location.',
          settings: _Settings.app,
        );
      }
      if (perm == LocationPermission.denied) {
        throw const _LocError('Allow location access to send where you are.');
      }
      // A quick fix first (last known), then the accurate one.
      final last = kIsWeb ? null : await Geolocator.getLastKnownPosition();
      if (last != null && mounted) _setMe(last, move: move);
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (mounted) _setMe(pos, move: move);
    } on _LocError catch (e) {
      if (mounted) {
        setState(() {
          _locError = e.message;
          _settingsFor = e.settings;
        });
      }
    } catch (_) {
      if (mounted && _me == null) {
        setState(
          () => _locError = 'Could not find your location. Try again outdoors or search below.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  _Settings? _settingsFor;

  void _setMe(Position p, {required bool move}) {
    setState(() => _me = p);
    if (move) {
      final here = LatLng(p.latitude, p.longitude);
      _map.move(here, 16);
      _pin = here;
      _reverse(here);
    }
  }

  // ── Address of the pin ────────────────────────────────────────────────────

  void _reverse(LatLng at) {
    _reverseDebounce?.cancel();
    setState(() => _resolving = true);
    _reverseDebounce = Timer(const Duration(milliseconds: 600), () async {
      final seq = ++_reverseSeq;
      PickedPlace place;
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          '/reverse',
          queryParameters: {
            'format': 'jsonv2',
            'lat': at.latitude,
            'lon': at.longitude,
            'zoom': 18,
            'addressdetails': 0,
          },
        );
        place = _placeFrom(res.data, at) ?? _coordsPlace(at);
      } catch (_) {
        place = _coordsPlace(at);
      }
      if (!mounted || seq != _reverseSeq) return;
      setState(() {
        _pinPlace = place;
        _resolving = false;
      });
    });
  }

  PickedPlace _coordsPlace(LatLng at) => (
    name: 'Dropped pin',
    address:
        '${at.latitude.toStringAsFixed(5)}, ${at.longitude.toStringAsFixed(5)}',
    lat: at.latitude,
    lng: at.longitude,
  );

  static PickedPlace? _placeFrom(Object? row, [LatLng? at]) {
    if (row is! Map) return null;
    final display = row['display_name'];
    if (display is! String || display.isEmpty) return null;
    final lat = at?.latitude ?? double.tryParse('${row['lat']}');
    final lng = at?.longitude ?? double.tryParse('${row['lon']}');
    if (lat == null || lng == null) return null;
    final named = row['name'];
    final first = display.split(',').first.trim();
    return (
      name: named is String && named.trim().isNotEmpty ? named.trim() : first,
      address: display,
      lat: lat,
      lng: lng,
    );
  }

  // ── Search ────────────────────────────────────────────────────────────────

  void _onQuery(String v) {
    _searchDebounce?.cancel();
    final q = v.trim();
    if (q.length < 2) {
      setState(() {
        _results = const [];
        _searchError = null;
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _searchDebounce = Timer(
      const Duration(milliseconds: 550),
      () => _search(q),
    );
  }

  Future<void> _search(String q) async {
    final seq = ++_searchSeq;
    try {
      final near = _me == null ? _pin : LatLng(_me!.latitude, _me!.longitude);
      final res = await _dio.get<List<dynamic>>(
        '/search',
        queryParameters: {
          'format': 'jsonv2',
          'limit': 15,
          'q': q,
          // Results near me first (not only: bounded stays off).
          'viewbox':
              '${near.longitude - 0.6},${near.latitude + 0.6},${near.longitude + 0.6},${near.latitude - 0.6}',
        },
      );
      final places = [for (final r in res.data ?? const []) ?_placeFrom(r)];
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = places;
        _searchError = places.isEmpty ? 'No places match "$q"' : null;
        _searching = false;
      });
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searchError =
            'Search is not available right now. Check your connection.';
        _searching = false;
      });
    }
  }

  void _pick(PickedPlace p) => Navigator.pop(context, p);

  void _showOnMap(PickedPlace p) {
    FocusScope.of(context).unfocus();
    final at = LatLng(p.lat, p.lng);
    _map.move(at, 17);
    setState(() {
      _pin = at;
      _pinPlace = p;
      _resolving = false;
      _results = const [];
      _query.clear();
    });
  }

  String _distance(PickedPlace p) {
    final me = _me;
    if (me == null) return '';
    final m = Geolocator.distanceBetween(
      me.latitude,
      me.longitude,
      p.lat,
      p.lng,
    );
    return m < 1000
        ? '${m.round()} m'
        : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km';
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final panel = dark ? const Color(0xFF16181D) : Colors.white;
    final searching = _query.text.trim().length >= 2;

    return Scaffold(
      backgroundColor: panel,
      appBar: AppBar(
        title: Text(widget.title),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              controller: _query,
              onChanged: _onQuery,
              textInputAction: TextInputAction.search,
              onSubmitted: (v) =>
                  v.trim().length >= 2 ? _search(v.trim()) : null,
              decoration: InputDecoration(
                hintText: 'Search a place or address',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _query.clear();
                          _onQuery('');
                        },
                      ),
                isDense: true,
                filled: true,
                fillColor: dark
                    ? const Color(0xFF23262D)
                    : const Color(0xFFF0F2F5),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        ),
      ),
      body: searching
          ? _searchResults(scheme)
          : _mapAndChoices(theme, scheme, panel),
    );
  }

  Widget _searchResults(ColorScheme scheme) {
    if (_searching && _results.isEmpty) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _searchError ?? '',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _results.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 72),
      itemBuilder: (_, i) {
        final p = _results[i];
        final d = _distance(p);
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: scheme.primary.withValues(alpha: 0.12),
            child: Icon(Icons.place_rounded, color: scheme.primary),
          ),
          title: Text(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            p.address,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: d.isEmpty
              ? null
              : Text(
                  d,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
          onTap: () => _showOnMap(p),
        );
      },
    );
  }

  Widget _mapAndChoices(ThemeData theme, ColorScheme scheme, Color panel) {
    final me = _me;
    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: _pin,
                  initialZoom: widget.initial != null ? 16 : 13,
                  onPositionChanged: (pos, hasGesture) {
                    if (!hasGesture) return;
                    if (!_moving) setState(() => _moving = true);
                    _pin = pos.center;
                  },
                  onMapEvent: (e) {
                    if (e is MapEventMoveEnd ||
                        e is MapEventFlingAnimationEnd) {
                      if (_moving) setState(() => _moving = false);
                      _reverse(_pin);
                    }
                  },
                ),
                children: [
                  TileLayer(
                    urlTemplate: osmTiles,
                    userAgentPackageName: osmPackageName,
                  ),
                  if (me != null)
                    MarkerLayer(
                      markers: [
                        Marker(
                          point: LatLng(me.latitude, me.longitude),
                          width: 22,
                          height: 22,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF2F80ED),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                              boxShadow: const [
                                BoxShadow(color: Colors.black26, blurRadius: 6),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  SimpleAttributionLayer.singleLink(text: '© OpenStreetMap contributors'),
                ],
              ),
              // The pin: the point that will be sent is under its tip.
              IgnorePointer(
                child: Center(
                  child: AnimatedSlide(
                    duration: const Duration(milliseconds: 150),
                    offset: Offset(0, _moving ? -0.62 : -0.5),
                    child: Icon(
                      Icons.location_on_rounded,
                      size: 52,
                      color: scheme.error,
                      shadows: const [
                        Shadow(
                          color: Colors.black38,
                          blurRadius: 8,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 14,
                bottom: 14,
                child: FloatingActionButton.small(
                  heroTag: 'locate-me',
                  tooltip: 'My location',
                  backgroundColor: panel,
                  foregroundColor: scheme.primary,
                  onPressed: _locating ? null : () => _locate(),
                  child: _locating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded),
                ),
              ),
            ],
          ),
        ),
        // Choices
        Material(
          color: panel,
          elevation: 8,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.offerLive) _liveTile(scheme),
              if (widget.offerCurrent) _currentTile(scheme),
                  _pinTile(scheme),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _liveTile(ColorScheme scheme) {
    final me = _me;
    return ListTile(
      enabled: me != null,
      leading: const CircleAvatar(
        backgroundColor: Color(0xFF22C55E),
        child: Icon(Icons.share_location_rounded, color: Colors.white),
      ),
      title: const Text('Share live location', style: TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(me == null ? 'Finding you…' : 'They see you move on the map while it is on'),
      onTap: me == null
          ? null
          : () async {
              final d = await _chooseDuration();
              if (d == null || !mounted) return;
              final trip = await _askDestination();
              if (trip == null || !mounted) return;
              Navigator.pop(context, LiveShareChoice(d, me, destination: trip.destination, mode: trip.mode));
            },
    );
  }

  /// "Where are you going?": pick a destination (with car or walking) so the
  /// chat sees the route and ETA, or share without one. Null = cancelled.
  Future<({TripDestination? destination, TravelMode mode})?> _askDestination() async {
    final choice = await showModalBottomSheet<({bool pick, TravelMode mode})>(
      context: context,
      showDragHandle: true,
      builder: (c) => const _DestinationSheet(),
    );
    if (choice == null || !mounted) return null;
    if (!choice.pick) return (destination: null, mode: choice.mode);
    final place = await Navigator.of(context).push<PickedPlace>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => LocationPickerScreen(
          title: 'Choose destination',
          useLabel: 'Go here',
          offerCurrent: false,
          initial: _me == null ? null : LatLng(_me!.latitude, _me!.longitude),
        ),
      ),
    );
    if (place == null) return null;
    final name = place.name.trim().isNotEmpty ? place.name.trim() : place.address.trim();
    return (
      destination: TripDestination(lat: place.lat, lng: place.lng, name: name.isEmpty ? 'Destination' : name),
      mode: choice.mode,
    );
  }

  Future<Duration?> _chooseDuration() => showDialog<Duration>(
        context: context,
        builder: (c) {
          Widget option(String label, Duration d) => ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text(label),
                onTap: () => Navigator.pop(c, d),
              );
          return SimpleDialog(
            title: const Text('Share live location for'),
            children: [
              option('15 minutes', const Duration(minutes: 15)),
              option('1 hour', const Duration(hours: 1)),
              option('8 hours', const Duration(hours: 8)),
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 4, 24, 8),
                child: Text(
                  'People in this chat see where you are, also while ChitChat is in the background or your screen is off. You can stop at any time.',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          );
        },
      );

  Widget _currentTile(ColorScheme scheme) {
    final me = _me;
    if (_locError != null && me == null) {
      return ListTile(
        leading: CircleAvatar(
          backgroundColor: scheme.errorContainer,
          child: Icon(Icons.location_disabled_rounded, color: scheme.error),
        ),
        title: Text(_locError!, style: const TextStyle(fontSize: 14)),
        trailing: _settingsFor == null
            ? TextButton(
                onPressed: () => _locate(),
                child: const Text('Try again'),
              )
            : TextButton(
                onPressed: () => _settingsFor == _Settings.location
                    ? Geolocator.openLocationSettings()
                    : Geolocator.openAppSettings(),
                child: const Text('Settings'),
              ),
      );
    }
    final accuracy = me?.accuracy.round();
    return ListTile(
      enabled: me != null,
      leading: const CircleAvatar(
        backgroundColor: Color(0xFF2F80ED),
        child: Icon(Icons.near_me_rounded, color: Colors.white),
      ),
      title: Text(
        widget.currentLabel,
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(me == null ? 'Finding you…' : 'Accurate to $accuracy m'),
      onTap: me == null
          ? null
          : () async {
              final at = LatLng(me.latitude, me.longitude);
              final here =
                  _pinPlace != null &&
                      Geolocator.distanceBetween(
                            _pinPlace!.lat,
                            _pinPlace!.lng,
                            at.latitude,
                            at.longitude,
                          ) <
                          30
                  ? _pinPlace!
                  : _coordsPlace(at);
              _pick((
                name: here.name == 'Dropped pin' ? 'My location' : here.name,
                address: here.address,
                lat: at.latitude,
                lng: at.longitude,
              ));
            },
    );
  }

  Widget _pinTile(ColorScheme scheme) {
    final p = _pinPlace;
    final busy = _resolving || _moving || p == null;
    String line = 'Finding the address…';
    if (!busy) line = p.name == p.address ? p.address : '${p.name} · ${p.address}';
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: scheme.error,
        child: const Icon(Icons.location_on_rounded, color: Colors.white),
      ),
      title: Text(
        widget.useLabel,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        line,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Icon(
        Icons.send_rounded,
        color: busy ? scheme.outline : scheme.primary,
      ),
      onTap: () => _pick(p ?? _coordsPlace(_pin)),
    );
  }
}

enum _Settings { location, app }

class _LocError implements Exception {
  const _LocError(this.message, {this.settings});
  final String message;
  final _Settings? settings;
}


/// The destination step of "Share live location".
class _DestinationSheet extends StatefulWidget {
  const _DestinationSheet();

  @override
  State<_DestinationSheet> createState() => _DestinationSheetState();
}

class _DestinationSheetState extends State<_DestinationSheet> {
  TravelMode _mode = TravelMode.car;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
              backgroundColor: scheme.primaryContainer,
              child: Icon(Icons.flag_rounded, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text('Where are you going?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
          ]),
          const SizedBox(height: 10),
          Text(
            'Add your destination and the chat sees your route, where you are now and when you will arrive. '
            'If you are running late, ChitChat Alerts lets them know the new arrival time.',
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13.5),
          ),
          const SizedBox(height: 16),
          SegmentedButton<TravelMode>(
            segments: const [
              ButtonSegment(value: TravelMode.car, icon: Icon(Icons.directions_car_rounded), label: Text('Driving')),
              ButtonSegment(value: TravelMode.foot, icon: Icon(Icons.directions_walk_rounded), label: Text('Walking')),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, (pick: true, mode: _mode)),
            icon: const Icon(Icons.place_rounded),
            label: const Text('Choose destination'),
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: () => Navigator.pop(context, (pick: false, mode: _mode)),
            icon: const Icon(Icons.share_location_rounded),
            label: const Text('Share without a destination'),
          ),
        ]),
      ),
    );
  }
}
