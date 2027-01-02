import 'package:chitchat/features/chats/data/live_location.dart';
import 'package:chitchat/features/chats/data/trip_route.dart';
import 'package:chitchat/features/chats/widgets/trip_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

LiveLocation _trip({int lateMin = 0, bool arrived = false, TravelMode mode = TravelMode.car, double remain = 4300}) {
  final first = DateTime.now().add(const Duration(minutes: 12));
  return LiveLocation(
    uid: 'u1',
    lat: -26.1,
    lng: 28.0,
    until: DateTime.now().add(const Duration(hours: 1)),
    dest: const TripDestination(lat: -26.2, lng: 28.1, name: 'Sandton City'),
    mode: mode,
    eta: first.add(Duration(minutes: lateMin)),
    etaFirst: first,
    remainM: remain,
    totalM: 10000,
    arrived: arrived,
    arrivedAt: arrived ? first.add(Duration(minutes: lateMin)) : null,
  );
}

Widget _host(List<Widget> tiles, Brightness b) => ProviderScope(
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(brightness: b),
        home: Scaffold(
          backgroundColor: b == Brightness.dark ? const Color(0xFF0B0D11) : const Color(0xFFEDEFF2),
          body: Center(
            child: SizedBox(
              width: 300,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final t in tiles) Padding(padding: const EdgeInsets.all(6), child: t),
              ]),
            ),
          ),
        ),
      ),
    );

void main() {
  for (final b in Brightness.values) {
    testWidgets('trip tiles lay out without overflow (${b.name})', (tester) async {
      tester.view.physicalSize = const Size(340, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_host([
        TripTile(trip: _trip(), name: 'Kgaogelo', mine: true, onStop: () {}),
        TripTile(trip: _trip(lateMin: 9, remain: 2100), name: 'Kgaogelo'),
        TripTile(trip: _trip(arrived: true, mode: TravelMode.foot, remain: 0), name: 'Thapelo'),
      ], b));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('On time'), findsWidgets);
      expect(find.text('9 min late'), findsOneWidget);
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/trip_tile_${b.name}.png'));
    });
  }
}
