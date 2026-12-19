import 'dart:async';

import 'package:chitchat/core/firebase/firebase_providers.dart';
import 'package:chitchat/features/chats/data/chat_repository.dart';
import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/providers/chat_providers.dart';
import 'package:chitchat/features/chats/services/delivery_receipts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repo implements ChatRepository {
  final marked = <(String chatId, DateTime since)>[];
  @override
  Future<void> markDeliveredSince(String chatId, String uid, DateTime since) async => marked.add((chatId, since));
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

InboxEntry _chat(String id, {required String msgId, required String from, required DateTime at, int unread = 0}) => InboxEntry(
      chatId: id,
      type: ChatType.direct,
      unreadCount: unread,
      lastMessage: LastMessage(id: msgId, text: 'hi', type: 'text', senderId: from, at: at),
    );

void main() {
  test('marks new messages from others delivered, once, from any screen', () async {
    final repo = _Repo();
    final inbox = StreamController<List<InboxEntry>>();
    final c = ProviderContainer(overrides: [
      currentUidProvider.overrideWithValue('me'),
      chatRepositoryProvider.overrideWithValue(repo),
      inboxProvider.overrideWith((ref) => inbox.stream),
    ]);
    addTearDown(c.dispose);
    c.read(deliveryReceiptsProvider).start();
    final t0 = DateTime(2026, 12, 17, 10);

    // App start: one chat waiting (unread), one already read, one where I spoke last.
    inbox.add([
      _chat('a', msgId: 'a1', from: 'ann', at: t0, unread: 2),
      _chat('b', msgId: 'b1', from: 'bob', at: t0),
      _chat('c', msgId: 'c1', from: 'me', at: t0, unread: 0),
    ]);
    await pumpEventQueue();
    expect(repo.marked.map((m) => m.$1), ['a']);
    expect(repo.marked.single.$2.isBefore(t0), isTrue);

    // Same rows again (e.g. a pin change): nothing new to mark.
    inbox.add([
      _chat('a', msgId: 'a1', from: 'ann', at: t0, unread: 2),
      _chat('b', msgId: 'b1', from: 'bob', at: t0),
    ]);
    await pumpEventQueue();
    expect(repo.marked, hasLength(1));

    // Bob sends while I am in Settings: marked from just before his last one.
    final t1 = t0.add(const Duration(minutes: 5));
    inbox.add([_chat('b', msgId: 'b2', from: 'bob', at: t1, unread: 1)]);
    await pumpEventQueue();
    expect(repo.marked.last.$1, 'b');
    expect(repo.marked.last.$2.isBefore(t0) || repo.marked.last.$2 == t0.subtract(const Duration(seconds: 1)), isTrue);

    // My own new message: nothing to mark.
    inbox.add([_chat('b', msgId: 'b3', from: 'me', at: t1.add(const Duration(minutes: 1)))]);
    await pumpEventQueue();
    expect(repo.marked, hasLength(2));
    await inbox.close();
  });
}
