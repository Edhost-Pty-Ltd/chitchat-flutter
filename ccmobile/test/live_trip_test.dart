import 'package:chitchat/features/chats/data/live_location.dart';
import 'package:chitchat/features/chats/data/trip_route.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

LiveLocation _trip({DateTime? eta, DateTime? etaFirst, bool arrived = false, DateTime? arrivedAt}) => LiveLocation(
      uid: 'u1',
      lat: -26.1,
      lng: 28.0,
      until: DateTime.now().add(const Duration(hours: 1)),
      dest: const TripDestination(lat: -26.2, lng: 28.1, name: 'Sandton City'),
      eta: eta,
      etaFirst: etaFirst,
      arrived: arrived,
      arrivedAt: arrivedAt,
    );

void main() {
  final first = DateTime(2027, 1, 2, 14, 0);

  test('a trip is on time until the ETA moves past the first estimate', () {
    expect(_trip(eta: first, etaFirst: first).lateMinutes, 0);
    expect(_trip(eta: first.subtract(const Duration(minutes: 3)), etaFirst: first).lateMinutes, 0);
    expect(_trip(eta: first.add(const Duration(minutes: 12)), etaFirst: first).lateMinutes, 12);
  });

  test('after arriving, lateness is measured at the arrival time', () {
    final t = _trip(eta: first.add(const Duration(minutes: 30)), etaFirst: first, arrived: true, arrivedAt: first.add(const Duration(minutes: 7)));
    expect(t.lateMinutes, 7);
    expect(t.active, isFalse);
  });

  test('the straight-line estimate uses the travel mode speed', () {
    const a = LatLng(-26.0, 28.0);
    const b = LatLng(-26.1, 28.0); // about 11 km
    final car = TripRouter.instance.estimate(a, b, TravelMode.car);
    final foot = TripRouter.instance.estimate(a, b, TravelMode.foot);
    expect(car.estimated, isTrue);
    expect(car.distanceM, closeTo(11100 * 1.3, 300));
    expect(foot.duration > car.duration * 8, isTrue);
    expect(TripRouter.instance.estimate(a, b, TravelMode.car, speedMs: 20).duration < car.duration, isTrue);
  });

  test('durations and distances read naturally', () {
    expect(formatTripDuration(const Duration(minutes: 12)), '12 min');
    expect(formatTripDuration(const Duration(minutes: 65)), '1 h 5 min');
    expect(formatTripDistance(850), '850 m');
    expect(formatTripDistance(4321), '4.3 km');
  });
}
