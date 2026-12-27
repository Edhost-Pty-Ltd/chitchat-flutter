import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ionicons/ionicons.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../chats/screens/location_picker_screen.dart';

/// Where an order goes: an address line and, when known, the map point.
typedef DeliverySpot = ({String address, double? lat, double? lng});

/// Checkout's delivery address: finds where the phone is, shows it on a
/// small map with its street address and asks "Deliver here?". Yes uses it;
/// No (or no location) lets the customer pick on the map or type it.
class DeliveryLocationField extends StatefulWidget {
  const DeliveryLocationField({super.key, required this.onChanged, this.error});

  /// The confirmed or typed spot (null while nothing usable is entered).
  final ValueChanged<DeliverySpot?> onChanged;
  final String? error;

  @override
  State<DeliveryLocationField> createState() => _DeliveryLocationFieldState();
}

enum _Stage { locating, ask, confirmed, manual }

class _DeliveryLocationFieldState extends State<DeliveryLocationField> {
  static final _dio = Dio(BaseOptions(
    baseUrl: 'https://nominatim.openstreetmap.org',
    headers: {'Accept-Language': 'en', if (!kIsWeb) 'User-Agent': 'ChitChat/1.0 (+https://chitchat.app)'},
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 12),
  ));

  _Stage _stage = _Stage.locating;
  LatLng? _at;
  String? _address;
  String? _why;
  final _typed = TextEditingController();
  LatLng? _picked;

  @override
  void initState() {
    super.initState();
    _locate();
    _typed.addListener(_emitTyped);
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _stage = _Stage.locating;
      _why = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw 'Location is turned off on this phone.';
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw 'ChitChat may not use your location.';
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      final at = LatLng(pos.latitude, pos.longitude);
      final address = await _reverse(at);
      if (!mounted) return;
      setState(() {
        _at = at;
        _address = address;
        _stage = _Stage.ask;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _why = e is String ? e : 'Could not find where you are.';
        _stage = _Stage.manual;
      });
      _emitTyped();
    }
  }

  static Future<String> _reverse(LatLng at) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>('/reverse', queryParameters: {
        'format': 'jsonv2',
        'lat': at.latitude,
        'lon': at.longitude,
        'zoom': 18,
      });
      final display = res.data?['display_name'];
      if (display is String && display.isNotEmpty) return display;
    } catch (_) {}
    return '${at.latitude.toStringAsFixed(5)}, ${at.longitude.toStringAsFixed(5)}';
  }

  void _confirm() {
    setState(() => _stage = _Stage.confirmed);
    widget.onChanged((address: _address!, lat: _at!.latitude, lng: _at!.longitude));
  }

  /// Choose the delivery point on the map (search, or drag the pin).
  Future<void> _editOnMap() async {
    final place = await Navigator.of(context).push<Object?>(MaterialPageRoute(
      builder: (_) => LocationPickerScreen(
        title: 'Delivery point',
        useLabel: 'Deliver here',
        offerCurrent: false,
        initial: _at,
      ),
    ));
    if (place is! PickedPlace || !mounted) return;
    setState(() {
      _at = LatLng(place.lat, place.lng);
      _address = place.address;
      _stage = _Stage.confirmed;
    });
    widget.onChanged((address: place.address, lat: place.lat, lng: place.lng));
  }

  void _typeInstead() {
    setState(() {
      _stage = _Stage.manual;
      _picked = null;
    });
    _emitTyped();
  }

  void _emitTyped() {
    if (_stage != _Stage.manual) return;
    final t = _typed.text.trim();
    widget.onChanged(t.length < 5 ? null : (address: t, lat: _picked?.latitude, lng: _picked?.longitude));
  }

  Future<void> _pickOnMap() async {
    final place = await Navigator.of(context).push<Object?>(MaterialPageRoute(
      builder: (_) => LocationPickerScreen(
        title: 'Delivery address',
        useLabel: 'Deliver here',
        offerCurrent: false,
        initial: _picked ?? _at,
      ),
    ));
    if (place is! PickedPlace || !mounted) return;
    _picked = LatLng(place.lat, place.lng);
    _typed.text = place.address;
    _emitTyped();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: switch (_stage) {
        _Stage.locating => Container(
            height: 150,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(16)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6)),
              const SizedBox(height: 12),
              Text('Finding your location…', style: TextStyle(color: scheme.onSurfaceVariant)),
            ]),
          ),
        _Stage.ask || _Stage.confirmed => _here(context),
        _Stage.manual => _manual(context),
      },
    );
  }

  Widget _here(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = _stage == _Stage.confirmed;
    const green = Color(0xFF16A34A);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 140,
          child: Stack(children: [
            IgnorePointer(
              child: FlutterMap(
                // A new point (picked on the map) redraws it there.
                key: ValueKey(_at),
                options: MapOptions(initialCenter: _at!, initialZoom: 16),
                children: [
                  TileLayer(urlTemplate: osmTiles, userAgentPackageName: osmPackageName),
                  MarkerLayer(markers: [
                    Marker(
                      point: _at!,
                      width: 44,
                      height: 44,
                      child: Icon(Icons.location_on_rounded, size: 44, color: confirmed ? green : scheme.primary),
                    ),
                  ]),
                ],
              ),
            ),
            Positioned(
              right: 8,
              bottom: 6,
              child: Text('© OpenStreetMap', style: TextStyle(fontSize: 9, color: Colors.black.withValues(alpha: 0.55))),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      // "Current address" with an edit button that opens the map.
      Material(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: _editOnMap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(children: [
              Icon(confirmed ? Ionicons.checkmarkCircle : Ionicons.navigateCircleOutline, color: confirmed ? green : scheme.primary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(confirmed ? 'Delivery address' : 'Current address',
                      style: TextStyle(fontWeight: FontWeight.w700, color: confirmed ? green : null)),
                  const SizedBox(height: 2),
                  Text(_address ?? '', maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: scheme.onSurfaceVariant, height: 1.3)),
                ]),
              ),
              IconButton(
                tooltip: 'Change on the map',
                onPressed: _editOnMap,
                icon: Icon(Ionicons.createOutline, color: scheme.primary),
              ),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (!confirmed) ...[
        Text('Is this where your order should go?', style: TextStyle(fontWeight: FontWeight.w600, color: widget.error != null ? scheme.error : null)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _editOnMap,
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              child: const Text('No, change it'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: _confirm,
              style: FilledButton.styleFrom(
                backgroundColor: green,
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: const Text('Yes, deliver here', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      ] else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: _typeInstead, icon: const Icon(Ionicons.createOutline, size: 16), label: const Text('Type the address instead')),
        ),
    ]);
  }

  Widget _manual(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_why != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Icon(Ionicons.locationOutline, size: 16, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(child: Text(_why!, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13))),
            TextButton(onPressed: _locate, child: const Text('Try again')),
          ]),
        ),
      TextField(
        controller: _typed,
        minLines: 2,
        maxLines: 3,
        maxLength: 500,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: 'Delivery address',
          hintText: 'Street, suburb, city, postal code',
          errorText: widget.error,
          counterText: '',
          filled: true,
          fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.primary, width: 1.6)),
        ),
      ),
      const SizedBox(height: 6),
      Wrap(children: [
        TextButton.icon(onPressed: _pickOnMap, icon: const Icon(Ionicons.mapOutline, size: 17), label: const Text('Pick on the map')),
        if (_at != null && _address != null)
          TextButton.icon(
            onPressed: () => setState(() => _stage = _Stage.ask),
            icon: const Icon(Ionicons.navigateOutline, size: 17),
            label: const Text('Use where I am'),
          ),
      ]),
    ]);
  }
}
