import 'package:cloud_firestore/cloud_firestore.dart';

/// Small, null-safe readers for Firestore maps.
DateTime? readTime(Object? v) => switch (v) {
      Timestamp t => t.toDate(),
      DateTime d => d,
      int ms => DateTime.fromMillisecondsSinceEpoch(ms),
      _ => null,
    };

String? readString(Object? v) => v is String && v.isNotEmpty ? v : null;
bool readBool(Object? v, [bool fallback = false]) => v is bool ? v : fallback;
int readInt(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;
List<String> readStringList(Object? v) => v is List ? v.whereType<String>().toList() : const [];
Map<String, dynamic> readMap(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};

/// Map of uid -> time (receipts).
Map<String, DateTime> readTimeMap(Object? v) {
  final out = <String, DateTime>{};
  if (v is Map) {
    v.forEach((k, value) {
      // A pending serverTimestamp() is null locally; treat it as "now".
      out[k as String] = readTime(value) ?? DateTime.now();
    });
  }
  return out;
}
