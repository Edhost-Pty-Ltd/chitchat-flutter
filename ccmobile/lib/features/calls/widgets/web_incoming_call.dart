import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/avatar.dart';
import '../data/call_repository.dart';
import '../domain/call_models.dart';
import '../providers/call_controller.dart';

/// The web's incoming-call ringer (phones use the native call screen).
/// Closes itself when the call stops ringing for me: answered elsewhere,
/// declined on my phone, cancelled or missed.
Future<void> showWebIncomingCall(BuildContext context, CallDoc call, String callerName) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _WebIncomingCall(call: call, callerName: callerName),
    );

class _WebIncomingCall extends ConsumerStatefulWidget {
  const _WebIncomingCall({required this.call, required this.callerName});
  final CallDoc call;
  final String callerName;
  @override
  ConsumerState<_WebIncomingCall> createState() => _WebIncomingCallState();
}

class _WebIncomingCallState extends ConsumerState<_WebIncomingCall> {
  final _ring = AudioPlayer();
  StreamSubscription<CallDoc?>? _sub;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_startRing());
    final me = ref.read(currentUidProvider);
    _sub = ref.read(callRepositoryProvider).watchCall(widget.call.id).listen((doc) {
      final stillForMe = doc != null &&
          ((doc.status == CallDocStatus.ringing && doc.calleeId == me) ||
              (me != null && doc.ringingFor.contains(me) && doc.isLive));
      if (!stillForMe) _close();
    }, onError: (_) => _close());
  }

  Future<void> _startRing() async {
    try {
      await _ring.setAsset('assets/incoming-ring.wav'); // a ringtone, not the caller's ringback
      await _ring.setLoopMode(LoopMode.one);
      // Browsers may refuse sound until the page was clicked; the dialog
      // still shows.
      await _ring.play();
    } catch (_) {}
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.read(callControllerProvider.notifier);
    final video = widget.call.type == CallType.video;
    return AlertDialog(
      contentPadding: const EdgeInsets.fromLTRB(24, 28, 24, 8),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Avatar(name: widget.callerName, photoPath: widget.call.caller.photoPath, size: 88),
        const SizedBox(height: 16),
        Text(widget.callerName, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(video ? 'Incoming video call' : 'Incoming voice call', style: Theme.of(context).textTheme.bodyMedium),
      ]),
      actionsAlignment: MainAxisAlignment.spaceEvenly,
      actions: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFF0284A)),
          onPressed: () {
            _close();
            unawaited(c.reject(widget.call.id));
          },
          icon: const Icon(Icons.call_end_rounded),
          label: const Text('Decline'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
          onPressed: () {
            _close();
            unawaited(c.answer(widget.call.id));
          },
          icon: Icon(video ? Icons.videocam_rounded : Icons.call_rounded),
          label: const Text('Answer'),
        ),
      ],
    );
  }
}
