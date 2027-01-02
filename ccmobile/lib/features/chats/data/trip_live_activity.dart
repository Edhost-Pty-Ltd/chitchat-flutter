import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../profile/providers/display_name.dart';
import 'active_trips.dart';
import 'live_location.dart';

/// iPhone: a live trip on the lock screen and in the Dynamic Island
/// (ios/Runner/LiveActivity, widget in ios/TripLiveActivity). Quietly does
/// nothing until the widget extension is in the app, or on other platforms.
class TripLiveActivity {
  TripLiveActivity._();
  static const _channel = MethodChannel('chitchat/live_activity');

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static String idFor(String chatId, String messageId) => '${chatId}_$messageId';

  static Future<void> upsert(Map<String, Object?> data) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<bool>('upsert', data);
    } catch (e) {
      debugPrint('[trip] live activity upsert: $e');
    }
  }

  static Future<void> end(Map<String, Object?> data) async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('end', data);
    } catch (e) {
      debugPrint('[trip] live activity end: $e');
    }
  }

  /// The values the widget shows, from a live trip.
  static Map<String, Object?> fromLive(String chatId, String messageId, LiveLocation l, String who) => {
        'tripId': idFor(chatId, messageId),
        'who': who,
        'destName': l.dest?.name ?? 'Destination',
        'mode': l.mode.id,
        'eta': (l.eta ?? l.etaFirst)?.millisecondsSinceEpoch ?? 0,
        'etaFirst': l.etaFirst?.millisecondsSinceEpoch ?? 0,
        'remainM': l.remainM ?? 0,
        'progress': (l.progress * 100).round(),
        'state': l.arrived ? 'arrived' : (l.active ? 'active' : 'ended'),
      };
}

/// iPhone viewers: keep a Live Activity for each trip shared with me while
/// the app is running. (When the app is closed, updates need Live Activity
/// pushes from the server: the next step.)
final tripActivityWatcherProvider = Provider<void>((ref) {
  if (!TripLiveActivity.supported) return;
  final subs = <String, ProviderSubscription<AsyncValue<LiveLocation?>>>{};
  void sync(List<ActiveTripRef> trips) {
    final me = ref.read(currentUidProvider);
    final wanted = {for (final t in trips) if (t.sharerUid != me) TripLiveActivity.idFor(t.chatId, t.messageId): t};
    for (final id in subs.keys.toList()) {
      if (!wanted.containsKey(id)) subs.remove(id)?.close();
    }
    for (final e in wanted.entries) {
      if (subs.containsKey(e.key)) continue;
      final t = e.value;
      subs[e.key] = ref.listen(liveLocationProvider(t.key), (_, next) {
        final l = next.value;
        if (l == null || !l.isTrip) return;
        final who = ref.read(displayNameProvider(t.sharerUid));
        final data = TripLiveActivity.fromLive(t.chatId, t.messageId, l, who);
        if (l.active) {
          TripLiveActivity.upsert(data);
        } else {
          TripLiveActivity.end(data);
        }
      }, fireImmediately: true);
    }
  }

  ref.listen(activeTripsProvider, (_, next) => sync(next.value ?? const []), fireImmediately: true);
  ref.onDispose(() {
    for (final s in subs.values) {
      s.close();
    }
  });
});
