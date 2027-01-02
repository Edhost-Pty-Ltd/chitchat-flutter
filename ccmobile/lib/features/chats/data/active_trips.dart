import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import 'live_location.dart';

/// A live location or trip shared in one of my chats (or by me):
/// users/{me}/activeTrips/{chatId}_{messageId}, kept by onLiveTripWritten.
/// The moving position comes from the live doc ([key]).
class ActiveTripRef {
  const ActiveTripRef({required this.chatId, required this.messageId, required this.sharerUid, required this.until, this.destName});
  final String chatId;
  final String messageId;
  final String sharerUid;
  final DateTime until;
  final String? destName;

  LiveKey get key => (chatId: chatId, messageId: messageId);
}

/// Live locations and trips going on now, newest first.
final activeTripsProvider = StreamProvider.autoDispose<List<ActiveTripRef>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(const []);
  return ref
      .watch(firestoreProvider)
      .collection('users')
      .doc(uid)
      .collection('activeTrips')
      .snapshots()
      .map((q) {
    final now = DateTime.now();
    final list = <ActiveTripRef>[
      for (final d in q.docs)
        if (d.data()['until'] is Timestamp && (d.data()['until'] as Timestamp).toDate().isAfter(now))
          ActiveTripRef(
            chatId: d.data()['chatId'] as String? ?? '',
            messageId: d.data()['messageId'] as String? ?? '',
            sharerUid: d.data()['sharerUid'] as String? ?? '',
            until: (d.data()['until'] as Timestamp).toDate(),
            destName: d.data()['destName'] as String?,
          ),
    ]..removeWhere((t) => t.chatId.isEmpty || t.messageId.isEmpty);
    list.sort((a, b) => b.until.compareTo(a.until));
    return list;
  });
});
