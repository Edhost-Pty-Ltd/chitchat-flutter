import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../domain/poll_results.dart';

/// The votes of one poll that this phone may read: everyone's in an open poll,
/// only mine in an anonymous one (the rules allow nothing else).
final pollVotesProvider = StreamProvider.autoDispose
    .family<Map<String, List<String>>, ({String chatId, String messageId, bool anonymous})>((ref, key) {
  final me = ref.watch(currentUidProvider);
  if (me == null) return const Stream.empty();
  return ref.watch(chatRepositoryProvider).watchVotes(key.chatId, key.messageId, onlyUid: key.anonymous ? me : null);
});

/// One message, live.
final pollMessageProvider = StreamProvider.autoDispose
    .family<ChatMessage?, ({String chatId, String messageId})>(
  (ref, key) => ref.watch(chatRepositoryProvider).watchMessage(key.chatId, key.messageId),
);

/// My polls waiting to be posted in a chat (chats/{chatId}/scheduled).
final scheduledPollsProvider = StreamProvider.autoDispose.family<List<ScheduledPoll>, String>((ref, chatId) {
  final me = ref.watch(currentUidProvider);
  if (me == null) return const Stream.empty();
  return ref.watch(chatRepositoryProvider).watchScheduledPolls(chatId, me);
});
