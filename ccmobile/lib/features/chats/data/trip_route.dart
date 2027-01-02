import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// How the person sharing a live location with a destination is travelling.
enum TravelMode {
  car('car', 'Driving'),
  foot('foot', 'Walking');

  const TravelMode(this.id, this.label);
  final String id;
  final String label;

  /// Fallback speed when no route is available (km/h, city traffic / walking).
  double get fallbackKmh => this == TravelMode.car ? 40 : 4.8;

  static TravelMode fromId(String? id) => id == 'foot' ? TravelMode.foot : TravelMode.car;
}

/// A route from where someone is to where they are going.
class TripRoute {
  const TripRoute({required this.duration, required this.distanceM, required this.points, this.estimated = false});

  final Duration duration;
  final double distanceM;

  /// The road path (simplified), empty when [estimated].
  final List<LatLng> points;

  /// No routing service answer: a straight-line guess.
  final bool estimated;
}

/// Routes from the FOSSGIS OpenStreetMap routing servers (OSRM, car and foot
/// profiles; free, fair use, no key). Falls back to a straight-line estimate.
class TripRouter {
  TripRouter._();
  static final instance = TripRouter._();

  static const _maxPoints = 400;

  final _dio = Dio(
    BaseOptions(
      baseUrl: 'https://routing.openstreetmap.de',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
      headers: {if (!kIsWeb) 'User-Agent': 'ChitChat/1.0 (+https://chitchat.app)'},
    ),
  );

  Future<TripRoute> route(LatLng from, LatLng to, TravelMode mode) async {
    try {
      final profile = mode == TravelMode.car ? 'routed-car/route/v1/driving' : 'routed-foot/route/v1/foot';
      final res = await _dio.get<Map<String, dynamic>>(
        '/$profile/${from.longitude},${from.latitude};${to.longitude},${to.latitude}',
        queryParameters: {'overview': 'simplified', 'geometries': 'geojson'},
      );
      final routes = res.data?['routes'];
      if (routes is List && routes.isNotEmpty) {
        final r = routes.first as Map<String, dynamic>;
        final coords = ((r['geometry'] as Map?)?['coordinates'] as List?) ?? const [];
        final pts = <LatLng>[
          for (final c in coords)
            if (c is List && c.length >= 2) LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
        ];
        return TripRoute(
          duration: Duration(seconds: ((r['duration'] as num?) ?? 0).round()),
          distanceM: ((r['distance'] as num?) ?? 0).toDouble(),
          points: _thin(pts),
        );
      }
    } catch (e) {
      debugPrint('[trip] route failed, estimating: $e');
    }
    return estimate(from, to, mode);
  }

  /// Straight-line distance × 1.3 (roads are not straight) at a typical speed.
  TripRoute estimate(LatLng from, LatLng to, TravelMode mode, {double? speedMs}) {
    final straight = Geolocator.distanceBetween(from.latitude, from.longitude, to.latitude, to.longitude);
    final road = straight * 1.3;
    final ms = (speedMs != null && speedMs > 1.5) ? speedMs : mode.fallbackKmh / 3.6;
    return TripRoute(duration: Duration(seconds: (road / ms).round()), distanceM: road, points: const [], estimated: true);
  }

  static List<LatLng> _thin(List<LatLng> pts) {
    if (pts.length <= _maxPoints) return pts;
    final step = (pts.length / _maxPoints).ceil();
    return [
      for (var i = 0; i < pts.length; i += step) pts[i],
      if ((pts.length - 1) % step != 0) pts.last,
    ];
  }
}

/// Shorter text for a duration: "12 min", "1 h 5 min".
String formatTripDuration(Duration d) {
  final m = math.max(1, (d.inSeconds / 60).round());
  if (m < 60) return '$m min';
  final h = m ~/ 60;
  final rest = m % 60;
  return rest == 0 ? '$h h' : '$h h $rest min';
}

/// "850 m", "4.3 km", "23 km".
String formatTripDistance(double m) =>
    m < 1000 ? '${(m / 10).round() * 10} m' : '${(m / 1000).toStringAsFixed(m < 10000 ? 1 : 0)} km';
