import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/storage/cached_stream.dart';
import '../../../core/storage/local_db.dart';
import '../domain/call_models.dart';

class CallRepository {
  CallRepository(this._db, {LocalDb? local}) : _local = local ?? LocalDb.disabled();
  final FirebaseFirestore _db;
  final LocalDb _local;

  Stream<CallDoc?> watchCall(String callId) =>
      _db.collection('calls').doc(callId).snapshots().map((s) => s.exists ? CallDoc.fromDoc(s) : null);

  /// The call from the server; within [timeout] (a phone just woken by
  /// CallKit may still be reconnecting) it falls back to the local cache,
  /// where the incoming-call listener usually has it already.
  Future<CallDoc?> getCall(String callId, {Duration timeout = const Duration(seconds: 6)}) async {
    final ref = _db.collection('calls').doc(callId);
    DocumentSnapshot<Map<String, dynamic>> s;
    try {
      s = await ref.get().timeout(timeout);
    } catch (_) {
      s = await ref.get(const GetOptions(source: Source.cache));
    }
    return s.exists ? CallDoc.fromDoc(s) : null;
  }

  /// Calls ringing for me right now (in-app ringer while the app is open).
  Stream<List<CallDoc>> watchIncoming(String uid) => _db
      .collection('calls')
      .where('participants', arrayContains: uid)
      .where('status', isEqualTo: 'ringing')
      .where('createdAt', isGreaterThan: Timestamp.fromDate(DateTime.now().subtract(const Duration(minutes: 2))))
      .snapshots()
      .map((q) => q.docs
          .map(CallDoc.fromDoc)
          .where((c) => c.calleeId == uid || c.ringingFor.contains(uid))
          .toList());

  /// Live calls I was added to and am still being rung for (group calls).
  /// Separate from [watchIncoming]: the call may be answered already and
  /// older than its two-minute window. The server drops expired invites.
  Stream<List<CallDoc>> watchInvites(String uid) => _db
      .collection('calls')
      .where('ringingFor', arrayContains: uid)
      .snapshots()
      .map((q) => q.docs.map(CallDoc.fromDoc).where((c) => c.isLive).toList());

  /// Cache-first (core/storage/cached_stream.dart).
  Stream<List<CallHistoryEntry>> watchHistory(String uid) => cachedQuery(
        db: _local,
        owner: uid,
        coll: 'calls',
        query: _db.collection('users').doc(uid).collection('callHistory').orderBy('createdAt', descending: true).limit(200),
        decode: CallHistoryEntry.fromMap,
        sortKey: (m) => m['createdAt'] is Timestamp ? (m['createdAt'] as Timestamp).millisecondsSinceEpoch : 0,
      );

  Future<void> markAllSeen(String uid, List<CallHistoryEntry> entries) async {
    final unseen = entries.where((e) => !e.seen).toList();
    if (unseen.isEmpty) return;
    final batch = _db.batch();
    for (final e in unseen.take(450)) {
      batch.update(_db.collection('users').doc(uid).collection('callHistory').doc(e.callId), {'seen': true});
    }
    await batch.commit();
  }

  Future<void> deleteEntry(String uid, String callId) =>
      _db.collection('users').doc(uid).collection('callHistory').doc(callId).delete();

  Future<void> clearHistory(String uid) async {
    final q = await _db.collection('users').doc(uid).collection('callHistory').limit(450).get();
    final batch = _db.batch();
    for (final d in q.docs) {
      batch.delete(d.reference);
    }
    await batch.commit();
  }
}

final callRepositoryProvider = Provider<CallRepository>(
  (ref) => CallRepository(ref.watch(firestoreProvider), local: ref.watch(localDbProvider)),
);

final callHistoryProvider = StreamProvider<List<CallHistoryEntry>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(callRepositoryProvider).watchHistory(uid);
});

final missedCallsProvider = Provider<int>(
  (ref) => (ref.watch(callHistoryProvider).value ?? const []).where((e) => e.missed && !e.seen).length,
);
