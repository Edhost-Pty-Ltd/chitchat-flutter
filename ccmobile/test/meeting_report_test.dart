import 'package:chitchat/features/chats/widgets/meeting_report.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _start = DateTime(2027, 1, 2, 14, 0).millisecondsSinceEpoch;
Map<String, dynamic> _report() => {
      'kind': 'report',
      'meetingId': 'm1',
      'title': 'Team Sync Meeting',
      'startedAt': _start,
      'endedAt': _start + 42 * 60000,
      'durationMs': 42 * 60000,
      'messageCount': 5,
      'attendees': [
        {'name': 'You', 'kind': 'user', 'totalMs': 42 * 60000, 'pct': 100, 'drops': 0, 'handRaises': 0, 'consistent': true, 'joinedAt': _start},
        {'name': 'Blessing Mthembu', 'kind': 'user', 'totalMs': 30 * 60000, 'pct': 71, 'drops': 2, 'handRaises': 1, 'consistent': false, 'joinedAt': _start + 60000},
      ],
      'polls': [
        {'question': 'Ship on Friday?', 'total': 3, 'options': [{'label': 'Yes', 'votes': 2}, {'label': 'No', 'votes': 1}], 'winner': ['Yes']},
      ],
      'recordings': [],
      'transcript': [
        {'n': 'Blessing Mthembu', 's': 'u2', 'me': false, 'k': 'text', 't': 'Can you share the screen?', 'at': _start + 120000},
        {'n': 'You', 's': 'u1', 'me': true, 'k': 'text', 't': 'Yes I see 👌', 'at': _start + 180000},
        {'n': 'Neo Dlamini', 's': 'u3', 'me': false, 'k': 'file', 't': 'plan.pdf', 'u': 'https://example.com/plan.pdf', 'at': _start + 240000},
        {'n': 'You', 's': 'u1', 'me': true, 'k': 'poll', 't': 'Ship on Friday?', 'at': _start + 300000},
        {'n': 'Neo Dlamini', 's': 'u3', 'me': false, 'k': 'text', 't': 'Thanks everyone', 'at': _start + 360000},
      ],
    };

Widget _app(Widget child) => ProviderScope(child: MaterialApp(debugShowCheckedModeBanner: false, home: child));

void main() {
  testWidgets('the report card and the full report lay out', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Scaffold(body: Center(child: MeetingReportCard(data: _report())))));
    expect(tester.takeException(), isNull);
    expect(find.text('Team Sync Meeting'), findsOneWidget);
    expect(find.text('2 attended'), findsOneWidget);
    await expectLater(find.byType(MeetingReportCard), matchesGoldenFile('goldens/meeting_report_card.png'));

    await tester.tap(find.text('Open full report'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Blessing Mthembu'), findsOneWidget);
    expect(find.text('You'), findsWidgets);
    await expectLater(find.byType(MeetingReportScreen), matchesGoldenFile('goldens/meeting_report_chat.png'));
    for (final tab in ['Attendance (2)', 'Polls (1)', 'Recordings (0)']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  test('copy text labels every line with who sent it', () {
    final text = MeetingReport(_report()).asText();
    expect(text, contains('Blessing Mthembu: Can you share the screen?'));
    expect(text, contains('You: Yes I see'));
    expect(text, contains('Neo Dlamini: 📎 plan.pdf'));
  });
}
