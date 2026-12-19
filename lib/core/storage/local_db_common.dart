import 'package:cloud_firestore/cloud_firestore.dart';

/// One cached Firestore document.
class CachedDoc {
  const CachedDoc(this.id, this.data, this.savedAt);
  final String id;
  final Map<String, dynamic> data;

  /// When this copy was written (ms since epoch).
  final int savedAt;

  bool olderThan(Duration age) => DateTime.now().millisecondsSinceEpoch - savedAt > age.inMilliseconds;
}

/// Firestore values as plain JSON: Timestamps become ms since epoch (the
/// model readers accept both), GeoPoints a lat/lng map, references their path.
Object? jsonSafe(Object? v) => switch (v) {
      null || String() || bool() || int() => v,
      double d => d.isFinite ? d : null,
      Timestamp t => t.millisecondsSinceEpoch,
      DateTime d => d.millisecondsSinceEpoch,
      GeoPoint g => {'latitude': g.latitude, 'longitude': g.longitude},
      DocumentReference r => r.path,
      Map m => {for (final e in m.entries) '${e.key}': jsonSafe(e.value)},
      Iterable l => [for (final e in l) jsonSafe(e)],
      _ => null,
    };

Map<String, dynamic> jsonSafeMap(Map<String, dynamic> m) => jsonSafe(m)! as Map<String, dynamic>;
