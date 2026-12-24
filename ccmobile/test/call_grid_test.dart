import 'package:chitchat/features/calls/domain/call_models.dart';
import 'package:chitchat/features/calls/providers/call_controller.dart';
import 'package:chitchat/features/calls/widgets/call_grid.dart';
import 'package:chitchat/features/contacts/data/contacts_repository.dart';
import 'package:chitchat/features/profile/data/profile_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

CallSession _session(int people) => CallSession(
      callId: 'c',
      room: 'call_c',
      type: CallType.audio,
      isOutgoing: true,
      otherUid: 'u1',
      otherName: 'Group',
      phase: CallPhase.connected,
      participants: ['me', for (var i = 1; i < people; i++) 'u$i'],
    );

Future<void> _pump(WidgetTester tester, int people, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      savedNameProvider.overrideWith((ref, uid) => 'Person $uid'),
      userProfileProvider.overrideWith((ref, uid) => Stream.value(null)),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: CallGrid(room: null, session: _session(people), myUid: 'me'),
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  const phone = Size(390, 640); // grid area on a phone between bars
  const tablet = Size(1000, 700);
  for (final size in [phone, tablet]) {
    for (final n in [1, 2, 3, 4, 6, 9, 12, 16, 30]) {
      testWidgets('$n people at ${size.width.toInt()}x${size.height.toInt()} lay out without overflow', (tester) async {
        await _pump(tester, n, size);
        expect(tester.takeException(), isNull);
        expect(find.text('You'), findsOneWidget);
      });
    }
  }

  testWidgets('30 people on a phone scroll and only build visible tiles', (tester) async {
    await _pump(tester, 30, phone);
    final built = find.textContaining('Person u', skipOffstage: false).evaluate().length;
    // 30 tiles exist, far fewer are built at once.
    expect(built, lessThan(30));
    await tester.drag(find.byType(GridView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(find.textContaining('Person u29'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('never shows more than 30 tiles', (tester) async {
    await _pump(tester, 40, tablet);
    final grid = tester.widget<GridView>(find.byType(GridView));
    expect((grid.childrenDelegate as SliverChildBuilderDelegate).childCount, 30);
  });
}
