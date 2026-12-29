import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:chitchat/features/chats/domain/chat_models.dart';
import 'package:chitchat/features/chats/domain/poll_results.dart';
import 'package:chitchat/features/chats/widgets/poll_sheet.dart';

const options = [PollOption(id: 'o0', text: 'Pizza'), PollOption(id: 'o1', text: 'Sushi'), PollOption(id: 'o2', text: 'Tacos')];

void main() {
  group('Poll model', () {
    test('an old poll (question, multiple, options) still reads', () {
      final p = Poll.fromMap({
        'question': 'Lunch?',
        'multiple': true,
        'options': [
          {'id': 'o0', 'text': 'A'},
          {'id': 'o1', 'text': 'B'},
        ],
      })!;
      expect(p.multiple, isTrue);
      expect(p.anonymous, isFalse);
      expect(p.ranked, isFalse);
      expect(p.closesAt, isNull);
      expect(p.options, hasLength(2));
    });

    test('reads anonymous, ranked and closesAt', () {
      final p = Poll.fromMap({
        'question': 'Q',
        'anonymous': true,
        'ranked': true,
        'closesAt': Timestamp.fromMillisecondsSinceEpoch(5000),
        'options': [
          {'id': 'o0', 'text': 'A'},
        ],
      })!;
      expect(p.anonymous, isTrue);
      expect(p.ranked, isTrue);
      expect(p.closesAt, DateTime.fromMillisecondsSinceEpoch(5000));
    });

    test('a message carries its tally', () {
      final m = ChatMessage.fromMap('c', 'm', {
        'senderId': 'a',
        'type': 'poll',
        'pollTally': {'voters': 2, 'counts': {'o0': 2}},
      });
      expect(m.pollTally!['voters'], 2);
    });
  });

  group('closing time', () {
    final now = DateTime(2027, 1, 1, 12);
    Poll at(Duration? d) => Poll(question: 'Q', options: options, closesAt: d == null ? null : now.add(d));

    test('labels', () {
      expect(pollEndsLabel(at(null), now), isNull);
      expect(pollEndsLabel(at(const Duration(days: 3)), now), 'Ends in 3 days');
      expect(pollEndsLabel(at(const Duration(hours: 2, minutes: 10)), now), 'Ends in 2 h');
      expect(pollEndsLabel(at(const Duration(minutes: 35)), now), 'Ends in 35 min');
      expect(pollEndsLabel(at(const Duration(seconds: 20)), now), 'Ends in 1 min');
      expect(pollEndsLabel(at(Duration.zero), now), 'Closed');
      expect(pollEndsLabel(at(const Duration(hours: -1)), now), 'Closed');
    });

    test('closed', () {
      expect(pollIsClosed(at(null), now), isFalse);
      expect(pollIsClosed(at(const Duration(minutes: 1)), now), isFalse);
      expect(pollIsClosed(at(Duration.zero), now), isTrue);
    });
  });

  group('PollResults', () {
    const plain = Poll(question: 'Q', options: options);

    test('counts the votes it can read when the server has no tally yet', () {
      final r = PollResults.of(plain, votes: {
        'a': ['o0'],
        'b': ['o0'],
        'c': ['o1'],
        'd': <String>[],
      });
      expect(r.voters, 3);
      expect(r.countOf('o0'), 2);
      expect(r.percentOf('o0'), '67%');
      expect(r.shareOf('o2'), 0);
      expect(r.winners, ['o0']);
    });

    test('a tie lists every leader', () {
      final r = PollResults.of(plain, votes: {
        'a': ['o0'],
        'b': ['o1'],
      });
      expect(r.winners, ['o0', 'o1']);
    });

    test('no votes, no winner, no division by zero', () {
      final r = PollResults.of(plain);
      expect(r.voters, 0);
      expect(r.winners, isEmpty);
      expect(r.percentOf('o0'), '0%');
    });

    test('the server tally wins over local votes (anonymous polls only have the tally)', () {
      const anon = Poll(question: 'Q', options: options, anonymous: true);
      final r = PollResults.of(
        anon,
        tally: {'voters': 4, 'counts': {'o0': 1, 'o1': 3}, 'winners': ['o1']},
        votes: {
          'me': ['o0'],
        },
      );
      expect(r.voters, 4);
      expect(r.countOf('o1'), 3);
      expect(r.countOf('o2'), 0);
      expect(r.isWinner('o1'), isTrue);
      expect(r.percentOf('o1'), '75%');
    });

    test('reads ranked rounds and Borda points', () {
      const ranked = Poll(question: 'Q', options: options, ranked: true);
      final r = PollResults.of(ranked, tally: {
        'voters': 5,
        'counts': {'o0': 2, 'o1': 2, 'o2': 1},
        'borda': {'o0': 5, 'o1': 6, 'o2': 4},
        'rounds': [
          {'counts': {'o0': 2, 'o1': 2, 'o2': 1}, 'eliminated': ['o2']},
          {'counts': {'o0': 2, 'o1': 3}, 'eliminated': <String>[]},
        ],
        'winners': ['o1'],
      });
      expect(r.rounds, hasLength(2));
      expect(r.rounds.first.eliminated, ['o2']);
      expect(r.borda!['o1'], 6);
      expect(r.winners, ['o1']);
    });

    test('ranked without a tally only knows first choices', () {
      const ranked = Poll(question: 'Q', options: options, ranked: true);
      final r = PollResults.of(ranked, votes: {
        'a': ['o1', 'o0'],
        'b': ['o1', 'o2'],
      });
      expect(r.countOf('o1'), 2);
      expect(r.countOf('o0'), 0);
    });
  });

  group('PollSheet', () {
    Future<void> open(WidgetTester tester, void Function(PollDraft?) onResult) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => onResult(await showModalBottomSheet<PollDraft>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const PollSheet(),
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('needs a question and two options; ranked turns multiple off; the draft carries the choices', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      PollDraft? result;
      await open(tester, (r) => result = r);

      FilledButton send() => tester.widget<FilledButton>(find.byType(FilledButton));
      expect(send().onPressed, isNull);

      await tester.enterText(find.widgetWithText(TextField, 'Question'), 'Where to eat?');
      await tester.enterText(find.widgetWithText(TextField, 'Option 1'), 'Pizza');
      await tester.pump();
      expect(send().onPressed, isNull);
      await tester.enterText(find.widgetWithText(TextField, 'Option 2'), 'Sushi');
      await tester.pump();
      expect(send().onPressed, isNotNull);

      await tester.tap(find.text('Anonymous voting'));
      await tester.tap(find.text('Allow multiple answers'));
      await tester.pump();
      await tester.tap(find.text('Ranked choice'));
      await tester.pump();
      await tester.tap(find.text('24 hours'));
      await tester.pump();

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      final r = result!;
      expect(r.question, 'Where to eat?');
      expect(r.options, ['Pizza', 'Sushi']);
      expect(r.anonymous, isTrue);
      expect(r.ranked, isTrue);
      expect(r.multiple, isFalse, reason: 'ranking replaces ticking several');
      expect(r.sendAt, isNull);
      expect(r.closesAt, isNotNull);
      expect(r.closesAt!.difference(DateTime.now()).inHours, inInclusiveRange(23, 24));
    });

    testWidgets('a plain poll has no extras', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      PollDraft? result;
      await open(tester, (r) => result = r);
      await tester.enterText(find.widgetWithText(TextField, 'Question'), 'Q?');
      await tester.enterText(find.widgetWithText(TextField, 'Option 1'), 'A');
      await tester.enterText(find.widgetWithText(TextField, 'Option 2'), 'B');
      await tester.pump();
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(result!.anonymous, isFalse);
      expect(result!.ranked, isFalse);
      expect(result!.closesAt, isNull);
      expect(result!.sendAt, isNull);
    });
  });
}
