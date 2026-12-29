import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../domain/chat_models.dart';
import '../domain/starred_message.dart';

/// My starred messages (users/{uid}/starred). Private: only I can read them.
class StarredRepository {
  StarredRepository(this._db);
  final FirebaseFirestore _db;

  /// Most I load at once.
  static const maxLoaded = 1000;

  CollectionReference<Map<String, dynamic>> _col(String uid) => _db.collection('users').doc(uid).collection('starred');

  /// Newest starred first.
  Stream<List<StarredMessage>> watch(String uid) => _col(uid)
      .orderBy('starredAt', descending: true)
      .limit(maxLoaded)
      .snapshots()
      .map((q) => [for (final d in q.docs) StarredMessage.fromMap(d.id, d.data())]);

  Future<void> star(String uid, ChatMessage m) => _col(uid).doc(m.id).set(StarredMessage.snapshotOf(m));

  Future<void> unstar(String uid, String messageId) => _col(uid).doc(messageId).delete();
}

final starredRepositoryProvider = Provider<StarredRepository>((ref) => StarredRepository(ref.watch(firestoreProvider)));

/// All my starred messages, newest starred first.
final starredProvider = StreamProvider<List<StarredMessage>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return const Stream.empty();
  return ref.watch(starredRepositoryProvider).watch(uid);
});

/// Ids of the messages I starred (bubbles show a star for these). Only
/// changes when a star is added or removed.
final starredIdsProvider = Provider<Set<String>>((ref) {
  final list = ref.watch(starredProvider).value ?? const <StarredMessage>[];
  return {for (final s in list) s.id};
});
