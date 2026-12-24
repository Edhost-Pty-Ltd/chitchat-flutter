import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../data/call_repository.dart';
import '../domain/call_models.dart';
import '../providers/call_controller.dart';
import 'native_call_ui.dart';

/// While the app is open, a ringing call doc for me shows the native incoming
/// call UI (the same UI the push shows when the app is in the background).
class IncomingCallWatcher {
  IncomingCallWatcher(this.ref);
  final Ref ref;
  StreamSubscription<dynamic>? _sub;
  StreamSubscription<dynamic>? _invites;
  final _shown = <String>{};

  void start() {
    ref.listen<String?>(currentUidProvider, (_, uid) => _watch(uid), fireImmediately: true);
  }

  void _watch(String? uid) {
    _sub?.cancel();
    _invites?.cancel();
    _sub = null;
    _invites = null;
    if (uid == null) return;
    final repo = ref.read(callRepositoryProvider);
    Future<void> show(List<CallDoc> calls) async {
      for (final call in calls) {
        if (_shown.add(call.id)) await ref.read(callControllerProvider.notifier).showIncoming(call);
      }
    }

    var ringing = <String>{};
    _sub = repo.watchIncoming(uid).listen((calls) async {
      // No longer ringing (answered on my other device, cancelled, missed):
      // close the ringer here unless this device took the call.
      final now = {for (final c in calls) c.id};
      final active = ref.read(callControllerProvider)?.callId;
      for (final gone in ringing.difference(now)) {
        if (gone != active) unawaited(NativeCallUi.endCall(gone).catchError((_) {}));
      }
      ringing = now;
      await show(calls);
    }, onError: (_) {});
    // Added to a group call that is already going.
    _invites = repo.watchInvites(uid).listen(show, onError: (_) {});
  }

  void dispose() {
    _sub?.cancel();
    _invites?.cancel();
  }
}

final incomingCallWatcherProvider = Provider<IncomingCallWatcher>((ref) {
  final w = IncomingCallWatcher(ref);
  ref.onDispose(w.dispose);
  return w;
});
