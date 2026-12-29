import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:chitchat/core/firebase/firebase_providers.dart';
import 'package:chitchat/core/widgets/highlight_text.dart';
import 'package:chitchat/features/chats/data/starred_repository.dart';
import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/domain/starred_message.dart';
import 'package:chitchat/features/chats/providers/chat_providers.dart';
import 'package:chitchat/features/chats/screens/starred_messages_screen.dart';
import 'package:chitchat/features/chats/widgets/chat_search_bar.dart';

void main() {
  group('StarredMessage', () {
    test('snapshot has only the keys the rules allow, and no storage path', () {
      final m = ChatMessage(
        id: 'm1',
        chatId: 'c1',
        senderId: 'bob',
        type: MessageType.image,
        text: 'look',
        media: const MediaInfo(path: 'chats/c1/media/a.jpg', fileName: 'a.jpg', mimeType: 'image/jpeg', size: 10),
        createdAt: DateTime(2027, 1, 1),
      );
      final snap = StarredMessage.snapshotOf(m);
      expect(snap.keys.toSet(), {'chatId', 'messageId', 'senderId', 'type', 'text', 'media', 'createdAt', 'starredAt'});
      expect((snap['media'] as Map).keys.toSet(), {'fileName', 'mimeType', 'size', 'durationMs'});
      expect(snap['createdAt'], isA<Timestamp>());
    });

    test('reads back what was saved', () {
      final s = StarredMessage.fromMap('m1', {
        'chatId': 'c1',
        'senderId': 'bob',
        'type': 'video',
        'media': {'durationMs': 65000},
        'createdAt': 1800000000000,
      });
      expect(s.type, MessageType.video);
      expect(s.typeLabel, 'Video 1:05');
      expect(s.summary, 'Video 1:05');
      expect(s.createdAt, isNotNull);
    });

    test('text wins as the summary, and search looks in text and file name', () {
      const s = StarredMessage(id: 'a', chatId: 'c', senderId: 'u', type: MessageType.file, text: 'the invoice', fileName: 'march.pdf');
      expect(s.summary, 'the invoice');
      expect(s.matches('INVOICE'), isTrue);
      expect(s.matches('march'), isTrue);
      expect(s.matches('april'), isFalse);
      expect(s.matches(''), isTrue);
    });
  });

  Future<void> pumpScreen(WidgetTester tester, List<StarredMessage> items, {String? chatId}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUidProvider.overrideWithValue('me'),
          starredProvider.overrideWith((ref) => Stream.value(items)),
          inboxProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: MaterialApp(home: StarredMessagesScreen(chatId: chatId)),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('empty state explains how to star', (tester) async {
    await pumpScreen(tester, const []);
    expect(find.text('No starred messages'), findsOneWidget);
    expect(find.textContaining('Hold a message'), findsOneWidget);
  });

  testWidgets('lists starred messages and filters them with the search box', (tester) async {
    await pumpScreen(tester, [
      StarredMessage(id: 'a', chatId: 'c1', senderId: 'me', type: MessageType.text, text: 'meet at the station', createdAt: DateTime(2027, 1, 1)),
      StarredMessage(id: 'b', chatId: 'c2', senderId: 'me', type: MessageType.text, text: 'bring the keys', createdAt: DateTime(2027, 1, 2)),
    ]);
    expect(find.byType(HighlightText), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), 'keys');
    await tester.pump();
    expect(find.byType(HighlightText), findsOneWidget);
    expect(tester.widget<HighlightText>(find.byType(HighlightText)).text, 'bring the keys');
  });

  testWidgets('one chat only when opened from its info screen', (tester) async {
    await pumpScreen(
      tester,
      [
        StarredMessage(id: 'a', chatId: 'c1', senderId: 'me', type: MessageType.text, text: 'in chat one'),
        StarredMessage(id: 'b', chatId: 'c2', senderId: 'me', type: MessageType.text, text: 'in chat two'),
      ],
      chatId: 'c2',
    );
    expect(find.byType(HighlightText), findsOneWidget);
    expect(tester.widget<HighlightText>(find.byType(HighlightText)).text, 'in chat two');
  });

  testWidgets('chat search bar shows "3 of 12" and the arrows call back', (tester) async {
    var older = 0, newer = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: ChatSearchBar(
            onQuery: (_) {},
            onClose: () {},
            onOlder: () => older++,
            onNext: () => newer++,
            position: 3,
            total: 12,
          ),
        ),
      ),
    );
    // The counter shows once something is typed.
    await tester.enterText(find.byType(TextField), 'hi');
    await tester.pump();
    expect(find.text('3 of 12'), findsOneWidget);
    await tester.tap(find.byTooltip('Older match'));
    await tester.tap(find.byTooltip('Newer match'));
    expect([older, newer], [1, 1]);
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('chat search bar says when nothing matches and disables the arrows', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: ChatSearchBar(onQuery: (_) {}, onClose: () {}, onOlder: () {}, onNext: () {}, position: 0, total: 0),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump();
    expect(find.text('No results'), findsOneWidget);
    final up = tester.widget<IconButton>(find.ancestor(of: find.byIcon(Ionicons.chevronUp), matching: find.byType(IconButton)));
    expect(up.onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 300));
  });
}
