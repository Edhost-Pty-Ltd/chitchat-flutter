import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/firebase/firebase_providers.dart';

/// Turns Firestore values (timestamps, references, nested maps) into plain JSON.
Object? jsonSafe(Object? v) => switch (v) {
      Timestamp t => t.toDate().toUtc().toIso8601String(),
      DateTime d => d.toUtc().toIso8601String(),
      GeoPoint g => {'latitude': g.latitude, 'longitude': g.longitude},
      DocumentReference r => r.path,
      Map m => {for (final e in m.entries) e.key.toString(): jsonSafe(e.value)},
      Iterable i => [for (final e in i) jsonSafe(e)],
      _ => v,
    };

/// Secrets and push tokens are never part of an export.
const _hidden = {'fid', 'voipToken', 'apnsToken'};

Map<String, dynamic> _clean(Map<String, dynamic> m) => {
      for (final e in m.entries)
        if (!_hidden.contains(e.key)) e.key: e.value,
    };

/// The JSON text of "Request my data".
String encodeExport(Map<String, Object?> sections, {DateTime? now}) => const JsonEncoder.withIndent('  ').convert({
      'exportedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'about': 'A copy of the account data ChitChat holds for you. Messages are not included: '
          'they stay on the server for 72 hours at most (or your disappearing timer) and live on your phone.',
      ...{for (final e in sections.entries) e.key: jsonSafe(e.value)},
    });

/// Settings > Privacy centre > Data and permissions > Request my data.
/// Built on this phone from documents the account can already read.
class DataExporter {
  DataExporter(this._db);
  final FirebaseFirestore _db;

  Future<Map<String, dynamic>?> _doc(String path) async => (await _db.doc(path).get()).data();
  Future<List<Map<String, dynamic>>> _list(String path, {int limit = 200}) async =>
      (await _db.collection(path).limit(limit).get()).docs.map((d) => {'id': d.id, ..._clean(d.data())}).toList();

  Future<File> export(String uid) async {
    final profile = await _doc('users/$uid');
    final sections = <String, Object?>{
      'profile': profile,
      'settings': await _doc('users/$uid/private/settings'),
      'security': await _doc('users/$uid/security/state'),
      'blockedUsers': await _list('users/$uid/blocked'),
      'devices': await _list('users/$uid/linkedDevices'),
      'signedInPhones': await _list('users/$uid/devices'),
      'securityActivity': await _list('users/$uid/securityEvents', limit: 100),
      'callHistory': await _list('users/$uid/callHistory'),
      'starredMessages': await _list('users/$uid/starred'),
    };
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/chitchat-my-data.json');
    await file.writeAsString(encodeExport(sections));
    return file;
  }
}

final dataExporterProvider = Provider<DataExporter>((ref) => DataExporter(ref.watch(firestoreProvider)));
