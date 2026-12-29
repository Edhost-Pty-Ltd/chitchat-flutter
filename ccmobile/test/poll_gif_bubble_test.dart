import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chitchat/app/brand_config.dart';
import 'package:chitchat/core/firebase/firebase_providers.dart';
import 'package:chitchat/features/chats/data/starred_repository.dart';
import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/providers/poll_providers.dart';
import 'package:chitchat/features/chats/widgets/message_bubble.dart';
import 'package:chitchat/features/gifs/widgets/gif_view.dart';

const _options = [PollOption(id: 'o0', text: 'Pizza'), PollOption(id: 'o1', text: 'Sushi')];

ChatMessage poll({
  bool anonymous = false,
  bool ranked = false,
  DateTime? closesAt,
  Map<String, dynamic>? tally,
  String sender = 'alice',
}) =>
    ChatMessage(
      id: 'p1',
      chatId: 'c1',
      senderId: sender,
      type: MessageType.poll,
      text: 'Lunch?',
      createdAt: DateTime(2027, 1, 1, 10),
      poll: Poll(question: 'Lunch?', options: _options, anonymous: anonymous, ranked: ranked, closesAt: closesAt),
      pollTally: tally,
    );

Future<void> pump(
  WidgetTester tester,
  ChatMessage m, {
  required bool mine,
  Map<String, List<String>> votes = const {},
}) {
  tester.view.physicalSize = const Size(900, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        brandProvider.overrideWithValue(BrandConfig.messenger),
        currentUidProvider.overrideWithValue(mine ? 'alice' : 'bob'),
        starredIdsProvider.overrideWithValue(const <String>{}),
        pollVotesProvider.overrideWith((ref, key) => Stream.value(votes)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: MessageBubble(message: m, isMine: mine, otherMembers: const ['bob'], showSender: false, onLongPress: () {}),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('an old plain poll shows its options and counts', (tester) async {
    await pump(tester, poll(), mine: false, votes: {
      'alice': ['o0'],
      'carol': ['o0'],
      'dan': ['o1'],
    });
    await tester.pump();
    expect(find.text('Lunch?'), findsWidgets);
    expect(find.text('Pizza'), findsOneWidget);
    expect(find.text('67%'), findsOneWidget);
    expect(find.text('3 votes'), findsOneWidget);
    expect(find.text('Anonymous'), findsNothing);
    expect(find.text('Remind'), findsNothing, reason: 'only the creator can remind');
  });

  testWidgets('anonymous poll: tag shown, counts come from the server tally', (tester) async {
    await pump(
      tester,
      poll(anonymous: true, tally: {'voters': 4, 'counts': {'o0': 1, 'o1': 3}, 'winners': ['o1']}),
      mine: false,
    );
    await tester.pump();
    expect(find.text('Anonymous'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
    expect(find.text('4 votes'), findsOneWidget);
  });

  testWidgets('closing time: "Ends in" while open, "Closed" with a winner mark after', (tester) async {
    await pump(tester, poll(closesAt: DateTime.now().add(const Duration(hours: 2, minutes: 5))), mine: false);
    await tester.pump();
    expect(find.text('Ends in 2 h'), findsOneWidget);
    expect(find.text('Select one'), findsOneWidget);

    await pump(
      tester,
      poll(closesAt: DateTime.now().subtract(const Duration(minutes: 1)), tally: {'voters': 2, 'counts': {'o0': 2, 'o1': 0}, 'winners': ['o0']}),
      mine: false,
    );
    await tester.pump();
    expect(find.text('Closed'), findsOneWidget);
    expect(find.text('Voting is closed'), findsOneWidget);
    expect(find.byIcon(Ionicons.trophy), findsOneWidget);
  });

  testWidgets('ranked poll tells people to tap in order and shows my rank', (tester) async {
    await pump(tester, poll(ranked: true), mine: false, votes: {
      'bob': ['o1', 'o0'],
    });
    await tester.pump();
    expect(find.text('Ranked'), findsOneWidget);
    expect(find.text('Tap in order of preference'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
    expect(find.text('2'), findsWidgets);
  });

  testWidgets('the creator of an open poll can remind people', (tester) async {
    await pump(tester, poll(closesAt: DateTime.now().add(const Duration(days: 1))), mine: true);
    await tester.pump();
    expect(find.text('Remind'), findsOneWidget);
    expect(find.text('Results'), findsOneWidget);
  });

  testWidgets('a disappearing message shows the timer icon', (tester) async {
    final m = ChatMessage(
      id: 'm1',
      chatId: 'c1',
      senderId: 'alice',
      type: MessageType.text,
      text: 'secret',
      createdAt: DateTime(2027, 1, 1, 10),
      expiresAt: DateTime.now().add(const Duration(hours: 1)),
    );
    await pump(tester, m, mine: false);
    await tester.pump();
    expect(find.byIcon(Ionicons.timerOutline), findsOneWidget);
    await pump(tester, m.copyWith(expiresAt: null), mine: false);
    await tester.pump();
    expect(find.byIcon(Ionicons.timerOutline), findsNothing);
  });

  testWidgets('a gif message shows the GIF tag; a gif from another host shows nothing', (tester) async {
    final gif = ChatMessage(
      id: 'g1',
      chatId: 'c1',
      senderId: 'alice',
      type: MessageType.gif,
      createdAt: DateTime(2027, 1, 1, 10),
      gif: const {'url': 'https://media.tenor.com/x/a.mp4', 'previewUrl': 'https://media.tenor.com/x/a.gif', 'w': 320, 'h': 240, 'provider': 'tenor'},
    );
    await pump(tester, gif, mine: false);
    await tester.pump();
    expect(find.byType(GifView), findsOneWidget);
    expect(find.text('GIF'), findsOneWidget);

    await pump(tester, gif.copyWith(gif: const {'url': 'https://evil.example.com/a.mp4', 'previewUrl': 'https://evil.example.com/a.gif', 'w': 320, 'h': 240}), mine: false);
    await tester.pump();
    expect(find.byType(GifView), findsNothing);
  });
}
