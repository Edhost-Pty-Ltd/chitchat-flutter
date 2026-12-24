import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/platform/platform_info.dart';
import '../../../core/widgets/avatar.dart';
import '../providers/call_controller.dart';
import 'immediate_drag.dart';

/// The other person's video (or their photo while they have none), for the
/// floating window and the phone's picture-in-picture.
class RemoteVideoView extends ConsumerWidget {
  const RemoteVideoView({super.key, required this.session});
  final CallSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(callControllerProvider.notifier);
    return ValueListenableBuilder<int>(
      valueListenable: c.roomVersion,
      builder: (context, _, _) {
        final remote = c.currentRoom()?.remoteParticipants.values.firstOrNull;
        final track = remote?.videoTrackPublications
            .where((p) => p.subscribed && !p.muted)
            .firstOrNull
            ?.track;
        if (track != null)
          return VideoTrackRenderer(track, fit: VideoViewFit.cover);
        return ColoredBox(
          color: const Color(0xFF1C1C1E),
          child: Center(
            child: Avatar(
              name: session.otherName,
              photoPath: session.otherPhotoPath,
              size: 56,
            ),
          ),
        );
      },
    );
  }
}

/// A minimised video call (WhatsApp): the other person in a small window
/// above every screen of the app. Drag it anywhere (it settles on the
/// nearer side); tap it to go back to the call.
class FloatingVideoCall extends ConsumerStatefulWidget {
  const FloatingVideoCall({super.key});

  @override
  ConsumerState<FloatingVideoCall> createState() => _FloatingVideoCallState();
}

class _FloatingVideoCallState extends ConsumerState<FloatingVideoCall>
    with SingleTickerProviderStateMixin {
  static const _w = 118.0;
  static const _h = 176.0;
  static const _margin = 10.0;
  Offset? _pos;
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Animation<Offset> _to = const AlwaysStoppedAnimation(Offset.zero);

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  Rect _area(MediaQueryData mq) => Rect.fromLTRB(
    _margin,
    mq.padding.top + _margin,
    mq.size.width - _w - _margin,
    mq.size.height - _h - mq.padding.bottom - 90, // above the tab bar
  );

  Offset _clamp(Offset o, Rect a) =>
      Offset(o.dx.clamp(a.left, a.right), o.dy.clamp(a.top, a.bottom));

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(callControllerProvider);
    if (session == null) return const SizedBox.shrink();
    final mq = MediaQuery.of(context);
    final area = _area(mq);
    final cur = _clamp(_pos ?? Offset(area.right, area.top + 60), area);
    return AnimatedBuilder(
      animation: _settle,
      builder: (context, child) {
        final p = _settle.isAnimating ? _to.value : cur;
        return Positioned(
          left: p.dx,
          top: p.dy,
          width: _w,
          height: _h,
          child: child!,
        );
      },
      child: ImmediateDrag(
        onUpdate: (d) {
          if (_settle.isAnimating) _settle.stop();
          setState(() => _pos = _clamp(cur + d, area));
        },
        onEnd: (v) {
          // Settle on the nearer side (a fling decides it).
          final right = v.pixelsPerSecond.dx.abs() > 500
              ? v.pixelsPerSecond.dx > 0
              : cur.dx + _w / 2 > mq.size.width / 2;
          final target = Offset(right ? area.right : area.left, cur.dy);
          _to = Tween(begin: cur, end: target).animate(
            CurvedAnimation(parent: _settle, curve: Curves.easeOutCubic),
          );
          _settle.forward(from: 0).then((_) {
            if (mounted) setState(() => _pos = target);
          });
        },
        onTap: ref.read(callControllerProvider.notifier).reopen,
        child: Material(
          elevation: 10,
          color: Colors.black,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RemoteVideoView(session: session),
              if (!session.micEnabled)
                const Positioned(
                  left: 6,
                  bottom: 6,
                  child: CircleAvatar(
                    radius: 12,
                    backgroundColor: Colors.black54,
                    child: Icon(
                      Icons.mic_off_rounded,
                      size: 14,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The phone's own picture-in-picture: leaving the app during a video call
/// keeps the other person in a small window over other apps. Android shows
/// the app's window (MainActivity); iOS 15+ shows the other person's video
/// track (AppDelegate.swift CallPip), so it is told which track that is.
class CallPip with WidgetsBindingObserver {
  CallPip(this._ref);
  final Ref _ref;
  static const _channel = MethodChannel('chitchat/pip');
  bool? _enabled;
  ProviderSubscription<bool>? _sub;

  String? _trackId;
  VoidCallback? _roomListener;

  void start() {
    if (!PlatformInfo.isAndroid && !PlatformInfo.isIOS) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed')
        _ref.read(inPipProvider.notifier).set(call.arguments == true);
    });
    _sub ??= _ref.listen<bool>(
      callControllerProvider.select(
        (s) => s != null && s.live && s.isVideo && s.phase != CallPhase.ringing,
      ),
      (_, on) => _set(on),
      fireImmediately: true,
    );
    // Listen for app lifecycle so we can imperatively enter PiP the moment
    // the user presses home/recents — eliminates the race condition entirely.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only Android needs the imperative path; iOS enters PiP via AVKit in
    // AppDelegate.swift without any Dart involvement.
    if (!PlatformInfo.isAndroid) return;
    if (state == AppLifecycleState.paused && _enabled == true) {
      // The user just pressed home / recents while a video call is live.
      // Tell native to enter PiP now — guaranteed to run before the app
      // is fully hidden, unlike relying on autoEnterEnabled alone.
      unawaited(_channel.invokeMethod<void>('enter').catchError((_) {}));
    }
  }

  void _set(bool on) {
    if (_enabled == on) return;
    _enabled = on;
    unawaited(_channel.invokeMethod<void>('setEnabled', on).catchError((_) {}));
    if (!PlatformInfo.isIOS) return;
    final c = _ref.read(callControllerProvider.notifier);
    if (on) {
      _roomListener ??= _sendTrack;
      c.roomVersion.addListener(_roomListener!);
      _sendTrack();
    } else {
      if (_roomListener != null) c.roomVersion.removeListener(_roomListener!);
      _trackId = null;
    }
  }

  /// iOS: the other person's video track, whenever the room changes.
  void _sendTrack() {
    final remote = _ref
        .read(callControllerProvider.notifier)
        .currentRoom()
        ?.remoteParticipants
        .values
        .firstOrNull;
    final track = remote?.videoTrackPublications
        .where((p) => p.subscribed && !p.muted)
        .firstOrNull
        ?.track;
    final id = track?.mediaStreamTrack.id;
    if (id == _trackId) return;
    _trackId = id;
    unawaited(_channel.invokeMethod<void>('setTrack', id).catchError((_) {}));
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sub?.close();
    try {
      if (_roomListener != null)
        _ref
            .read(callControllerProvider.notifier)
            .roomVersion
            .removeListener(_roomListener!);
    } catch (_) {}
  }
}

final callPipProvider = Provider<CallPip>((ref) {
  final p = CallPip(ref);
  ref.onDispose(p.dispose);
  return p;
});

class InPip extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

/// The app is showing in the phone's picture-in-picture window.
final inPipProvider = NotifierProvider<InPip, bool>(InPip.new);
