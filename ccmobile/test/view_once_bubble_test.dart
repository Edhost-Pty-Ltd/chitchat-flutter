import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:chitchat/app/brand_config.dart';
import 'package:chitchat/core/firebase/firebase_providers.dart';
import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/data/starred_repository.dart';
import 'package:chitchat/features/chats/widgets/message_bubble.dart';

ChatMessage photo({Map<String, DateTime> opened = const {}, String sender = 'alice', MessageType type = MessageType.image}) => ChatMessage(
      id: 'm1',
      chatId: 'c1',
      senderId: sender,
      type: type,
      media: const MediaInfo(path: 'chats/c1/media/a.jpg'),
      viewOnce: true,
      openedBy: opened,
      createdAt: DateTime(2027, 1, 1, 10),
    );

Future<void> pump(WidgetTester tester, ChatMessage m, {required bool mine}) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          brandProvider.overrideWithValue(BrandConfig.messenger),
          currentUidProvider.overrideWithValue(mine ? 'alice' : 'bob'),
          starredIdsProvider.overrideWithValue(const <String>{}),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: MessageBubble(message: m, isMine: mine, otherMembers: const ['bob'], showSender: false, onLongPress: () {}),
          ),
        ),
      ),
    );

void main() {
  testWidgets('recipient sees "Photo · view once" and no preview', (tester) async {
    await pump(tester, photo(), mine: false);
    expect(find.text('Photo · view once'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('recipient sees "Video · view once"', (tester) async {
    await pump(tester, photo(type: MessageType.video), mine: false);
    expect(find.text('Video · view once'), findsOneWidget);
  });

  testWidgets('sender sees "View once photo", then "Opened"', (tester) async {
    await pump(tester, photo(), mine: true);
    expect(find.text('View once photo'), findsOneWidget);
    await pump(tester, photo(opened: {'bob': DateTime(2027, 1, 1, 11)}), mine: true);
    await tester.pump();
    expect(find.text('Opened'), findsOneWidget);
  });

  testWidgets('recipient sees "Opened" after opening it', (tester) async {
    await pump(tester, photo(opened: {'bob': DateTime(2027, 1, 1, 11)}), mine: false);
    expect(find.text('Opened'), findsOneWidget);
  });
}
