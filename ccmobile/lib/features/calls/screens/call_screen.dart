import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/bottom_sheet_menu.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/reaction_overlay.dart';
import '../../chats/data/chat_repository.dart';
import '../../chats/widgets/chat_wallpaper.dart';
import '../../../core/firebase/session_claims.dart' show isCompanionProvider;
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../widgets/call_switch_modal.dart';
import '../data/call_data_mode.dart';
import '../providers/call_controller.dart';
import '../widgets/call_grid.dart';
import '../widgets/immediate_drag.dart';
import '../../../core/widgets/app_sheet.dart';
import '../widgets/desktop_call_panel.dart';

class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key, required this.callId});
  final String callId;
  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

void minimizeCall(
  BuildContext context,
  WidgetRef ref, {
  void Function(GoRouter router)? then,
}) {
  ref.read(callControllerProvider.notifier).minimize();
  final router = GoRouter.of(context);
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => _popCallRoutes(router, then: then),
  );
}

void _popCallRoutes(
  GoRouter router, {
  int guard = 0,
  void Function(GoRouter router)? then,
}) {
  if (guard > 6) {
    then?.call(router);
    return;
  }
  final config = router.routerDelegate.currentConfiguration;
  final top = config.matches.isEmpty ? '' : config.last.matchedLocation;
  final onCall =
      top.startsWith('/call/') || config.uri.path.startsWith('/call/');
  if (!onCall) {
    then?.call(router);
    return;
  }
  if (router.canPop()) {
    router.pop();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _popCallRoutes(router, guard: guard + 1, then: then),
    );
  } else {
    router.go(Routes.chats);
    then?.call(router);
  }
}

const _callBg = Color(0xFF0B0B0B);

class _CallScreenState extends ConsumerState<CallScreen>
    with SingleTickerProviderStateMixin {
  Timer? _autoClose;
  Timer? _autoHide;
  bool _controlsVisible = true;

  /// 1:1 video: my camera full screen and theirs in the small tile (tap
  /// the small tile to swap, like WhatsApp).
  bool _swapped = false;
  late final AnimationController _fadeCtrl;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _fade = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeInOut);
    _fadeCtrl.value = 1.0;
  }

  @override
  void dispose() {
    _autoClose?.cancel();
    _autoHide?.cancel();
    _fadeCtrl.dispose();
    super.dispose();
  }

  void _toggleControls() {
    _autoHide?.cancel();
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _fadeCtrl.forward();
      _autoHide = Timer(const Duration(seconds: 4), () {
        if (mounted) {
          setState(() {
            _controlsVisible = false;
            _fadeCtrl.reverse();
          });
        }
      });
    } else {
      _fadeCtrl.reverse();
    }
  }

  void _keepControlsVisible() {
    if (!_controlsVisible) return;
    _autoHide?.cancel();
    _autoHide = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        setState(() {
          _controlsVisible = false;
          _fadeCtrl.reverse();
        });
      }
    });
  }

  double _swipe = 0;
  void _onSwipe(DragUpdateDetails d) =>
      _swipe = math.max(0, _swipe + d.delta.dy);
  void _onSwipeEnd(DragEndDetails d) {
    final far = _swipe > 110 || (d.primaryVelocity ?? 0) > 700;
    _swipe = 0;
    final s = ref.read(callControllerProvider);
    if (far && s != null && s.live) minimizeCall(context, ref);
  }

  void _close() {
    ref.read(callControllerProvider.notifier).dismiss();
    _leave();
  }

  void _leave() {
    if (!mounted) return;
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.go(Routes.chats);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(callControllerProvider);
    final controller = ref.read(callControllerProvider.notifier);
    final brand = ref.watch(brandProvider);

    // Only a call on hold (a phone call took over, or this one is the held
    // one): "On hold" with Resume, instead of "This call has ended".
    final held = ref.watch(heldCallProvider);
    if (!(session?.live ?? false) && held != null) {
      if (held.callId != widget.callId) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted)
            GoRouter.of(context).pushReplacement(Routes.call(held.callId));
        });
        return const Scaffold(backgroundColor: _callBg);
      }
      return _OnHoldView(held: held);
    }
    // Switched to another call (call waiting): show that one instead.
    if (session != null && session.live && session.callId != widget.callId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted)
          GoRouter.of(context).pushReplacement(Routes.call(session.callId));
      });
      return const Scaffold(backgroundColor: _callBg);
    }
    if (session == null || session.callId != widget.callId) {
      return Scaffold(
        backgroundColor: brand.primary,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This call has ended',
                style: TextStyle(color: Colors.white, fontSize: 18),
              ),
              Gap.h16,
              FilledButton.tonal(onPressed: _close, child: const Text('Close')),
            ],
          ),
        ),
      );
    }

    if (session.phase == CallPhase.ended && _autoClose == null) {
      _autoClose = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) _close();
      });
    }

    // Start the auto-hide timer once the call connects and camera is on.
    if (session.cameraEnabled &&
        session.phase == CallPhase.connected &&
        _autoHide == null &&
        _controlsVisible) {
      _autoHide = Timer(const Duration(seconds: 3), () {
        if (mounted) {
          setState(() {
            _controlsVisible = false;
            _fadeCtrl.reverse();
          });
        }
      });
    }

    final screen = PopScope(
      canPop: session.phase == CallPhase.ended || session.minimized,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) minimizeCall(context, ref);
      },
      child: Scaffold(
        backgroundColor: _callBg,
        // Pinch anywhere to zoom my camera (the others see it live).
        body: _PinchZoom(
          enabled:
              session.cameraEnabled &&
              session.phase != CallPhase.ended &&
              DesktopCallScope.maybeOf(context) == null,
          child: ValueListenableBuilder<int>(
            valueListenable: controller.roomVersion,
            builder: (context, _, _) {
              final room = controller.currentRoom();
              // In the desktop call window: WhatsApp-for-Mac layout.
              final desk = DesktopCallScope.maybeOf(context);

              // ── Group call grid ──
              if (session.participants.length > 2) {
                return GestureDetector(
                  onTap: _toggleControls,
                  onVerticalDragUpdate: _onSwipe,
                  onVerticalDragEnd: _onSwipeEnd,
                  behavior: HitTestBehavior.opaque,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: _callBg),
                      SafeArea(
                        child: Column(
                          children: [
                            if (desk == null)
                              FadeTransition(
                                opacity: _fade,
                                child: _TopBar(session: session),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Column(
                                  children: [
                                    Text(
                                      session.otherName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    _CallStatus(session: session),
                                  ],
                                ),
                              ),
                            const _HeldCallBar(),
                            Gap.h8,
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: CallGrid(
                                  room: room,
                                  session: session,
                                  myUid: ref.read(currentUidProvider) ?? '',
                                ),
                              ),
                            ),
                            Gap.h12,
                            if (session.phase != CallPhase.ended)
                              desk != null
                                  ? _DesktopToolbar(
                                      session: session,
                                      scope: desk,
                                    )
                                  : FadeTransition(
                                      opacity: _fade,
                                      child: _Controls(
                                        session: session,
                                        onInteract: _keepControlsVisible,
                                      ),
                                    ),
                            desk != null ? Gap.h8 : Gap.h16,
                          ],
                        ),
                      ),
                      CallReactionOverlay(stream: controller.reactionStream()),
                    ],
                  ),
                );
              }

              // ── 1:1 call ──
              final remotes =
                  room?.remoteParticipants.values.toList() ?? const [];
              final primaryRemote = remotes.firstOrNull;
              final remoteVideo =
                  primaryRemote?.videoTrackPublications
                          .where((p) => p.subscribed && !p.muted)
                          .firstOrNull
                          ?.track
                      as VideoTrack?;
              final localVideo =
                  room
                          ?.localParticipant
                          ?.videoTrackPublications
                          .firstOrNull
                          ?.track
                      as VideoTrack?;
              final showRemoteVideo =
                  remoteVideo != null && session.phase != CallPhase.ended;
              final remoteMuted =
                  primaryRemote != null &&
                  !primaryRemote.isMicrophoneEnabled() &&
                  session.phase == CallPhase.connected;
              final isVideo =
                  showRemoteVideo ||
                  (session.cameraEnabled && localVideo != null);
              final myCameraOn =
                  session.cameraEnabled &&
                  localVideo != null &&
                  session.phase != CallPhase.ended;
              // Only while my camera is on; turning it off goes back to normal.
              final swapped = _swapped && myCameraOn;

              return GestureDetector(
                onTap: isVideo ? _toggleControls : null,
                // Swipe down: the call goes small and the app shows (WhatsApp).
                onVerticalDragUpdate: _onSwipe,
                onVerticalDragEnd: _onSwipeEnd,
                behavior: HitTestBehavior.opaque,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // ── Full screen: their feed (or mine, swapped) or wallpaper ──
                    if (swapped)
                      VideoTrackRenderer(
                        localVideo,
                        key: const ValueKey('big-local'),
                        fit: VideoViewFit.cover,
                        mirrorMode: session.frontCamera
                            ? VideoViewMirrorMode.mirror
                            : VideoViewMirrorMode.off,
                      )
                    else if (showRemoteVideo)
                      VideoTrackRenderer(
                        remoteVideo,
                        key: const ValueKey('big-remote'),
                        fit: VideoViewFit.cover,
                      )
                    else
                      ChatWallpaper(
                        tint: brand.primary,
                        background: _callBg,
                        forceDark: true,
                      ),

                    CallReactionOverlay(stream: controller.reactionStream()),

                    // ── Top bar + status info (fades on tap during video) ──
                    SafeArea(
                      child: Column(
                        children: [
                          if (desk == null)
                            FadeTransition(
                              opacity: isVideo
                                  ? _fade
                                  : const AlwaysStoppedAnimation(1),
                              child: _TopBar(
                                session: session,
                                // Flip camera button aligned below Add Participant (right side).
                                trailing: session.cameraEnabled
                                    ? _RoundTool(
                                        icon: Icons.flip_camera_ios_rounded,
                                        tooltip: 'Flip camera',
                                        onTap: () {
                                          controller.switchCamera();
                                          _keepControlsVisible();
                                        },
                                        small: true,
                                      )
                                    : null,
                              ),
                            ),
                          const _HeldCallBar(),
                          Expanded(
                            child: showRemoteVideo || swapped
                                ? const SizedBox.expand()
                                : Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _CallAvatar(
                                          name: session.otherName,
                                          photoPath: session.otherPhotoPath,
                                          size: desk != null ? 128 : null,
                                        ),
                                        if (desk != null) ...[
                                          Gap.h16,
                                          Text(
                                            session.otherName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 24,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          _CallStatus(session: session),
                                        ],
                                        if (remoteMuted ||
                                            session.screenShare ||
                                            session.remoteOnHold) ...[
                                          Gap.h16,
                                          Text(
                                            session.screenShare
                                                ? 'You are sharing your screen'
                                                : session.remoteOnHold
                                                ? '${session.otherName} put you on hold'
                                                : '${session.otherName} muted their mic',
                                            style: const TextStyle(
                                              color: Colors.white60,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ],
                                        if (remotes.length > 1) ...[
                                          Gap.h16,
                                          _ExtraParticipants(
                                            names: [
                                              for (final r in remotes.skip(1))
                                                r.name,
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                          ),

                          // ── Bottom controls (fades during video) ──
                          if (session.phase != CallPhase.ended)
                            desk != null
                                ? _DesktopToolbar(session: session, scope: desk)
                                : FadeTransition(
                                    opacity: isVideo
                                        ? _fade
                                        : const AlwaysStoppedAnimation(1),
                                    child: _Controls(
                                      session: session,
                                      onInteract: _keepControlsVisible,
                                    ),
                                  ),
                          if (session.phase != CallPhase.ended)
                            desk != null ? Gap.h8 : Gap.h16,
                        ],
                      ),
                    ),

                    // ── Small draggable tile: me, or them when swapped. Tap to swap. ──
                    if (myCameraOn)
                      _DraggablePip(
                        onTap: () {
                          setState(() => _swapped = !swapped);
                          _keepControlsVisible();
                        },
                        child: swapped
                            ? (showRemoteVideo
                                  ? VideoTrackRenderer(
                                      remoteVideo,
                                      key: const ValueKey('pip-remote'),
                                      fit: VideoViewFit.cover,
                                    )
                                  : ColoredBox(
                                      color: const Color(0xFF1C2333),
                                      child: Center(
                                        child: Avatar(
                                          name: session.otherName,
                                          photoPath: session.otherPhotoPath,
                                          size: 56,
                                        ),
                                      ),
                                    ))
                            : VideoTrackRenderer(
                                localVideo,
                                key: const ValueKey('pip-local'),
                                fit: VideoViewFit.cover,
                                mirrorMode: session.frontCamera
                                    ? VideoViewMirrorMode.mirror
                                    : VideoViewMirrorMode.off,
                              ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    // Desktop and wide browsers: the router shows this inside a floating,
    // movable call window (widgets/desktop_call_panel.dart).
    return screen;
  }
}

// ── Pinch to zoom my camera ───────────────────────────────────────────────────

/// Two fingers zoom my camera (front or back) up to the phone's maximum; the
/// zoom is applied to the captured picture, so everyone on the call sees it.
/// A pointer listener, so taps, swipes and the draggable tile still work.
/// Shows "2.4×" while zoomed; tap it to go back to 1×.
class _PinchZoom extends ConsumerStatefulWidget {
  const _PinchZoom({required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  ConsumerState<_PinchZoom> createState() => _PinchZoomState();
}

class _PinchZoomState extends ConsumerState<_PinchZoom> {
  final _points = <int, Offset>{};
  double? _startDistance;
  double _startZoom = 1;

  double _distance() {
    final p = _points.values.take(2).toList();
    return (p[0] - p[1]).distance;
  }

  void _update() {
    final c = ref.read(callControllerProvider.notifier);
    if (!widget.enabled || _points.length < 2) {
      _startDistance = null;
      return;
    }
    final d = _distance();
    if (_startDistance == null) {
      _startDistance = d;
      _startZoom = c.cameraZoom.value;
      return;
    }
    if (_startDistance! < 20) return;
    c.setCameraZoom(_startZoom * d / _startDistance!);
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.read(callControllerProvider.notifier);
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(
          onPointerDown: (e) {
            _points[e.pointer] = e.position;
            _update();
          },
          onPointerMove: (e) {
            if (!_points.containsKey(e.pointer)) return;
            _points[e.pointer] = e.position;
            _update();
          },
          onPointerUp: (e) {
            _points.remove(e.pointer);
            _startDistance = null;
          },
          onPointerCancel: (e) {
            _points.remove(e.pointer);
            _startDistance = null;
          },
          child: widget.child,
        ),
        if (widget.enabled)
          Positioned(
            left: 0,
            right: 0,
            bottom: 190,
            child: ValueListenableBuilder<double>(
              valueListenable: c.cameraZoom,
              builder: (context, z, _) => AnimatedOpacity(
                opacity: z > 1.01 ? 1 : 0,
                duration: const Duration(milliseconds: 180),
                child: Center(
                  child: IgnorePointer(
                    ignoring: z <= 1.01,
                    child: GestureDetector(
                      onTap: () => c.setCameraZoom(1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          '${z.toStringAsFixed(z >= 10 ? 0 : 1)}×',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ── Status ticker ─────────────────────────────────────────────────────────────

class _CallStatus extends ConsumerStatefulWidget {
  const _CallStatus({required this.session});
  final CallSession session;
  @override
  ConsumerState<_CallStatus> createState() => _CallStatusState();
}

class _CallStatusState extends ConsumerState<_CallStatus> {
  Timer? _tick;
  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _CallStatus old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final ticking = widget.session.phase == CallPhase.connected;
    if (ticking && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!ticking) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    var text = _statusText(session);
    final people = session.participants.length;
    if (people > 2 && session.phase != CallPhase.ended)
      text = '$text · $people people';
    return Text(
      text,
      style: const TextStyle(color: Colors.white60, fontSize: 15),
    );
  }

  String _statusText(CallSession session) =>
      callStatusLabel(session, DateTime.now());
}

/// My only ChitChat call is on hold (a phone call is going on): who it is,
/// Resume to go back to them, End to hang up.
class _OnHoldView extends ConsumerWidget {
  const _OnHoldView({required this.held});
  final CallSession held;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final c = ref.read(callControllerProvider.notifier);
    return Scaffold(
      backgroundColor: _callBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          ChatWallpaper(
            tint: brand.primary,
            background: _callBg,
            forceDark: true,
          ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(),
                _CallAvatar(
                  name: held.otherName,
                  photoPath: held.otherPhotoPath,
                ),
                Gap.h16,
                Text(
                  held.otherName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'On hold',
                  style: TextStyle(color: Colors.white60, fontSize: 16),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFFF453A),
                            minimumSize: const Size.fromHeight(52),
                          ),
                          onPressed: () async {
                            await c.endHeld();
                            if (context.mounted &&
                                Navigator.of(context).canPop())
                              Navigator.of(context).pop();
                          },
                          icon: const Icon(Icons.call_end_rounded),
                          label: const Text('End'),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF25D366),
                            minimumSize: const Size.fromHeight(52),
                          ),
                          onPressed: c.resumeHeld,
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: const Text('Resume'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The call on hold while I talk on another one (call waiting): who it is,
/// Merge (all three talk together), Swap to go back to them (this call goes
/// on hold), or End it.
class _HeldCallBar extends ConsumerWidget {
  const _HeldCallBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final held = ref.watch(heldCallProvider);
    if (held == null) return const SizedBox.shrink();
    final active = ref.watch(callControllerProvider);
    final c = ref.read(callControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
          child: Row(
            children: [
              const Icon(
                Icons.pause_circle_filled_rounded,
                color: Colors.white70,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      held.otherName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Text(
                      'On hold',
                      style: TextStyle(color: Colors.white60, fontSize: 13),
                    ),
                  ],
                ),
              ),
              // Merge: everyone on both calls talks together.
              if (active?.phase == CallPhase.connected)
                TextButton.icon(
                  onPressed: () async {
                    final error = await c.mergeHeld();
                    if (error != null && context.mounted)
                      showSnack(context, error, error: true);
                  },
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.call_merge_rounded, size: 18),
                  label: const Text('Merge'),
                ),
              TextButton(
                onPressed: c.resumeHeld,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('Swap'),
              ),
              IconButton(
                tooltip: 'End call on hold',
                onPressed: c.endHeld,
                icon: const Icon(
                  Icons.call_end_rounded,
                  color: Color(0xFFFF453A),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Top bar ───────────────────────────────────────────────────────────────────

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.session, this.trailing});
  final CallSession session;

  /// Extra button below "Add participant" (used for flip-camera during video).
  final Widget? trailing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(callControllerProvider.notifier);
    final isCompanion = ref.watch(isCompanionProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.md, Gap.sm, Gap.md, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RoundTool(
            icon: Icons.close_fullscreen_rounded,
            tooltip: 'Minimise call',
            onTap: () => minimizeCall(context, ref),
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  session.otherName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                _CallStatus(session: session),
                // Show "Switch to this device" when on companion or phone
                // and the call is connected/ringing on another device.
                if (session.phase == CallPhase.connected ||
                    session.phase == CallPhase.connecting)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: _SwitchDeviceButton(
                      session: session,
                      isCompanion: isCompanion,
                    ),
                  ),
              ],
            ),
          ),
          // Add participant + optional flip camera underneath.
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RoundTool(
                icon: Icons.person_add_alt_1_rounded,
                tooltip: 'Add participant',
                onTap: () => c.addParticipant(context),
              ),
              if (trailing != null) ...[const SizedBox(height: 8), trailing!],
            ],
          ),
        ],
      ),
    );
  }
}

// ── Other small widgets ───────────────────────────────────────────────────────

class _CallAvatar extends StatelessWidget {
  const _CallAvatar({required this.name, required this.photoPath, this.size});
  final String name;
  final String? photoPath;

  /// Fixed size (desktop call window); else from the screen width.
  final double? size;
  @override
  Widget build(BuildContext context) {
    final size =
        this.size ??
        (MediaQuery.sizeOf(context).width * 0.5).clamp(160.0, 240.0);
    if (photoPath != null)
      return Avatar(name: name, photoPath: photoPath, size: size);
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: Color(0xFF3B2F22),
        shape: BoxShape.circle,
      ),
      child: Icon(
        Icons.person_rounded,
        color: const Color(0xFFFFCB7A),
        size: size * 0.58,
      ),
    );
  }
}

class _RoundTool extends StatelessWidget {
  const _RoundTool({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.small = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool small;
  @override
  Widget build(BuildContext context) {
    final size = small ? 38.0 : 48.0;
    final iconSize = small ? 18.0 : 22.0;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0xFF1F1F1F),
        shape: const CircleBorder(side: BorderSide(color: Color(0x1FFFFFFF))),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, color: Colors.white, size: iconSize),
          ),
        ),
      ),
    );
  }
}

class _ExtraParticipants extends StatelessWidget {
  const _ExtraParticipants({required this.names});
  final List<String> names;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: Gap.sm,
    runSpacing: Gap.sm,
    alignment: WrapAlignment.center,
    children: [
      for (final n in names)
        CircleAvatar(
          radius: 16,
          backgroundColor: Colors.white.withValues(alpha: 0.16),
          child: Text(
            _initials(n),
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ),
    ],
  );
  static String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    return parts.length == 1
        ? parts.first[0].toUpperCase()
        : (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

// ── Controls pill ─────────────────────────────────────────────────────────────

class _Controls extends ConsumerWidget {
  const _Controls({required this.session, this.onInteract});
  final CallSession session;
  final VoidCallback? onInteract;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(callControllerProvider.notifier);
    void act(VoidCallback fn) {
      onInteract?.call();
      fn();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: Gap.lg),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E).withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(Radii.full),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _CallButton(
            icon: Icons.more_horiz_rounded,
            label: 'More',
            onTap: () => act(() => _showMoreSheet(context, ref, session)),
          ),
          // Camera on/off (shows "switch to video" confirmation when off).
          _CallButton(
            icon: session.cameraEnabled
                ? Icons.videocam_rounded
                : Icons.videocam_off_outlined,
            label: session.cameraEnabled ? 'Turn camera off' : 'Turn camera on',
            active: session.cameraEnabled,
            onTap: () => act(
              () => session.cameraEnabled
                  ? c.toggleCamera()
                  : _confirmCameraOn(context, c),
            ),
          ),
          _CallButton(
            icon: Icons.volume_up_rounded,
            label: session.speakerOn ? 'Speaker on' : 'Speaker off',
            active: session.speakerOn,
            onTap: () => act(c.toggleSpeaker),
          ),
          _CallButton(
            icon: session.micEnabled
                ? Icons.mic_none_rounded
                : Icons.mic_off_rounded,
            label: session.micEnabled ? 'Mute' : 'Unmute',
            active: !session.micEnabled,
            onTap: () => act(c.toggleMic),
          ),
          Semantics(
            button: true,
            label: 'End call',
            child: GestureDetector(
              onTap: () => act(c.hangUp),
              child: Container(
                width: 62,
                height: 62,
                decoration: const BoxDecoration(
                  color: Color(0xFFF0284A),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.call_end_rounded,
                  color: Colors.white,
                  size: 30,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showMoreSheet(
    BuildContext context,
    WidgetRef ref,
    CallSession session,
  ) async {
    final c = ref.read(callControllerProvider.notifier);
    final action = await showAppSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      isScrollControlled: true,
      builder: (_) =>
          _CallMoreSheet(session: session, quality: c.connectionQuality),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case 'screen':
        final ok = await c.toggleScreenShare();
        if (!ok && context.mounted)
          showSnack(
            context,
            'Screen sharing is not available on this device.',
            error: true,
          );
      case 'message':
        final chatId = await runWithProgress(
          context,
          () =>
              ref.read(chatRepositoryProvider).openDirectChat(session.otherUid),
          label: 'Opening chat...',
        );
        if (chatId != null && context.mounted)
          minimizeCall(
            context,
            ref,
            then: (router) => router.push(Routes.chat(chatId)),
          );
      case 'micmode':
        final mode = await showSheetMenu<CallMicMode>(
          context,
          title: 'Mic Mode',
          actions: const [
            SheetAction(
              CallMicMode.standard,
              'Standard',
              icon: Icons.mic_none_rounded,
            ),
            SheetAction(
              CallMicMode.isolation,
              'Voice isolation',
              icon: Icons.graphic_eq_rounded,
            ),
          ],
        );
        if (mode != null) c.setMicMode(mode);
      case 'noise':
        if (context.mounted) {
          await showAppSheet<void>(
            context: context,
            backgroundColor: Colors.transparent,
            isScrollControlled: true,
            builder: (_) => const _NoiseSheet(),
          );
        }
      default:
        if (action.startsWith('react:'))
          await c.sendReaction(action.substring(6));
    }
  }
}

// ── More sheet ────────────────────────────────────────────────────────────────

class _CallMoreSheet extends StatelessWidget {
  const _CallMoreSheet({required this.session, required this.quality});
  final CallSession session;
  final ValueListenable<String> quality;
  static const _quick = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

  @override
  Widget build(BuildContext context) {
    Widget row(
      String value,
      String title,
      IconData icon, {
      String? subtitle,
      bool divider = true,
    }) => InkWell(
      onTap: () => Navigator.pop(context, value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        decoration: BoxDecoration(
          border: divider
              ? const Border(
                  bottom: BorderSide(color: Color(0x1AFFFFFF), width: 0.6),
                )
              : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(color: Colors.white, fontSize: 17),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            Icon(icon, color: Colors.white, size: 22),
          ],
        ),
      ),
    );
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_rounded, size: 14, color: Colors.white),
                    SizedBox(width: 5),
                    Text(
                      'Encrypted in transit',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: Material(
                    color: const Color(0xFF3A3A3C),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.pop(context),
                      child: const SizedBox(
                        width: 44,
                        height: 44,
                        child: Icon(Icons.close_rounded, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final e in _quick)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.pop(context, 'react:$e'),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Text(e, style: const TextStyle(fontSize: 30)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: ColoredBox(
                color: const Color(0xFF2C2C2E),
                child: Column(
                  children: [
                    row(
                      'screen',
                      session.screenShare
                          ? 'Stop sharing screen'
                          : 'Share screen',
                      Icons.screen_share_outlined,
                    ),
                    row(
                      'message',
                      'Send message',
                      Icons.chat_bubble_outline_rounded,
                    ),
                    row(
                      'micmode',
                      'Mic Mode',
                      Icons.mic_none_rounded,
                      subtitle: session.micMode == CallMicMode.isolation
                          ? 'Voice isolation'
                          : 'Standard',
                    ),
                    row(
                      'noise',
                      'Noise suppression',
                      Icons.graphic_eq_rounded,
                      subtitle: 'Adjust noise, echo and auto-gain',
                      divider: false,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            ValueListenableBuilder<String>(
              valueListenable: quality,
              builder: (_, label, _) {
                final good = label.startsWith('Good');
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.signal_cellular_alt_rounded,
                      size: 18,
                      color: good
                          ? const Color(0xFF25D366)
                          : const Color(0xFFF5A623),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ── Control button ────────────────────────────────────────────────────────────

class _CallButton extends StatelessWidget {
  const _CallButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: active ? Colors.white : const Color(0xFF2C2C2E),
            shape: BoxShape.circle,
          ),
          child: Icon(
            icon,
            color: active ? Colors.black : Colors.white,
            size: 26,
          ),
        ),
      ),
    ),
  );
}

// ── Audio→video confirmation ──────────────────────────────────────────────────

Future<void> _confirmCameraOn(BuildContext context, CallController c) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Switch to video call?'),
      content: const Text(
        'Your camera will turn on and the other person will see you.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Switch to video'),
        ),
      ],
    ),
  );
  if (ok == true) await c.toggleCamera();
}

// ── Draggable local-video tile ────────────────────────────────────────────────

/// The small tile on a 1:1 video call (my camera, or theirs when swapped).
/// Drag it to any corner; tap it to swap it with the full screen view.
class _DraggablePip extends StatefulWidget {
  const _DraggablePip({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;
  @override
  State<_DraggablePip> createState() => _DraggablePipState();
}

class _DraggablePipState extends State<_DraggablePip>
    with SingleTickerProviderStateMixin {
  static const _w = 108.0;
  static const _h = 160.0;
  static const _margin = 12.0;

  /// Clear of the top bar (name, back, add) and the call buttons, so the
  /// tile never covers them.
  static const _topBar = 76.0;
  static const _controls = 150.0;
  Offset? _pos;

  late final AnimationController _snapCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late Animation<Offset> _snapAnim = const AlwaysStoppedAnimation(Offset.zero);

  @override
  void dispose() {
    _snapCtrl.dispose();
    super.dispose();
  }

  Rect _area(Size size, MediaQueryData mq) => Rect.fromLTRB(
    _margin,
    mq.padding.top + _topBar,
    size.width - _w - _margin,
    math.max(
      mq.padding.top + _topBar,
      size.height - _h - mq.padding.bottom - _controls,
    ),
  );

  Offset _clamp(Offset o, Rect a) =>
      Offset(o.dx.clamp(a.left, a.right), o.dy.clamp(a.top, a.bottom));

  void _snapToCorner(Size size, MediaQueryData mq) {
    final a = _area(size, mq);
    final cur = _effectivePos(size, mq);
    final cx = cur.dx + _w / 2;
    final cy = cur.dy + _h / 2;
    final corners = [a.topLeft, a.topRight, a.bottomLeft, a.bottomRight];
    final target = corners.reduce((p, q) {
      final dp = (p.dx + _w / 2 - cx).abs() + (p.dy + _h / 2 - cy).abs();
      final dq = (q.dx + _w / 2 - cx).abs() + (q.dy + _h / 2 - cy).abs();
      return dp < dq ? p : q;
    });
    _snapAnim = Tween<Offset>(
      begin: cur,
      end: target,
    ).animate(CurvedAnimation(parent: _snapCtrl, curve: Curves.easeOutCubic));
    _snapCtrl.forward(from: 0).then((_) {
      if (mounted) setState(() => _pos = target);
    });
  }

  Offset _effectivePos(Size size, MediaQueryData mq) =>
      _clamp(_pos ?? _area(size, mq).topRight, _area(size, mq));

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final cur = _effectivePos(size, mq);

    final tile = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          // Subtle dark gradient at the top so the icon is always visible.
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 36,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black38, Colors.transparent],
                ),
              ),
            ),
          ),
          Positioned(
            right: 6,
            top: 6,
            child: Container(
              decoration: const BoxDecoration(
                color: Colors.black38,
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(4),
              child: const Icon(
                Icons.open_in_full_rounded,
                color: Colors.white,
                size: 13,
              ),
            ),
          ),
        ],
      ),
    );

    return AnimatedBuilder(
      animation: _snapCtrl,
      builder: (context, child) {
        final pos = _snapCtrl.isAnimating ? _snapAnim.value : cur;
        return Positioned(
          left: pos.dx,
          top: pos.dy,
          width: _w,
          height: _h,
          // Moves as soon as the finger does (no long press), tap swaps.
          child: ImmediateDrag(
            onUpdate: (d) {
              if (_snapCtrl.isAnimating) _snapCtrl.stop();
              setState(
                () =>
                    _pos = _clamp(_effectivePos(size, mq) + d, _area(size, mq)),
              );
            },
            onEnd: (_) => _snapToCorner(size, mq),
            onTap: widget.onTap,
            child: child!,
          ),
        );
      },
      child: PhysicalModel(
        color: Colors.transparent,
        elevation: 8,
        borderRadius: BorderRadius.circular(14),
        child: tile,
      ),
    );
  }
}

/// The line under the name on the call screen, from the call's state alone
/// (CallSession, kept by CallController from the call doc and the media
/// connection). "Ringing..." only once the other phone acknowledged the
/// invitation (ackCall); before that "Calling...", whatever their online
/// status says.
String callStatusLabel(CallSession s, DateTime now) {
  String clock(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$sec' : '$m:$sec';
  }

  if (s.reconnecting && s.phase != CallPhase.ended) return 'Reconnecting...';
  return switch (s.phase) {
    CallPhase.ringing when s.isOutgoing =>
      s.signaling ? 'Connecting...' : (s.reached ? 'Ringing...' : 'Calling...'),
    CallPhase.ringing => 'Incoming call',
    CallPhase.connecting => 'Connecting call...',
    CallPhase.connected =>
      s.remoteOnHold ? 'On hold' : clock(now.difference(s.connectedAt ?? now)),
    CallPhase.ended => switch (s.endReason) {
      CallEndReason.busy => '${s.otherName} is on another call',
      CallEndReason.rejected => 'Call declined',
      // Nobody answered: their phone rang, or it was never reached.
      CallEndReason.missed =>
        s.isOutgoing && !s.reached ? 'User unavailable' : 'No answer',
      CallEndReason.failed => s.error ?? 'Call failed',
      // I ended it before it was answered.
      CallEndReason.hangup when s.isOutgoing && s.connectedAt == null =>
        'Call cancelled',
      _ => 'Call ended',
    },
  };
}

// ── Desktop toolbar (WhatsApp for Mac) ───────────────────────────────────────

/// The desktop call window's bottom bar: camera and mic (with their options)
/// on the left, reactions, screen sharing, add people and the chat in the
/// middle, end call on the right.
class _DesktopToolbar extends ConsumerWidget {
  const _DesktopToolbar({required this.session, required this.scope});
  final CallSession session;
  final DesktopCallScope scope;

  static const _quick = ['👍', '❤️', '😂', '😮', '😢', '🙏', '👏', '🎉'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(callControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            // Camera: on/off, then its options.
            _ToolPill(
              icon: session.cameraEnabled
                  ? Icons.videocam_rounded
                  : Icons.videocam_off_rounded,
              tooltip: session.cameraEnabled
                  ? 'Turn camera off'
                  : 'Turn camera on',
              on: session.cameraEnabled,
              onTap: () => session.cameraEnabled
                  ? c.toggleCamera()
                  : _confirmCameraOn(context, c),
              menu: [
                if (session.cameraEnabled)
                  _MenuEntry(
                    'flip',
                    Icons.flip_camera_ios_rounded,
                    'Switch camera',
                  ),
                _MenuEntry(
                  'camera',
                  session.cameraEnabled
                      ? Icons.videocam_off_rounded
                      : Icons.videocam_rounded,
                  session.cameraEnabled ? 'Turn camera off' : 'Turn camera on',
                ),
              ],
              onMenu: (v) {
                if (v == 'flip') c.switchCamera();
                if (v == 'camera')
                  session.cameraEnabled
                      ? c.toggleCamera()
                      : _confirmCameraOn(context, c);
              },
            ),
            const SizedBox(width: 8),
            // Microphone: mute, then voice isolation and the speaker.
            _ToolPill(
              icon: session.micEnabled
                  ? Icons.mic_rounded
                  : Icons.mic_off_rounded,
              tooltip: session.micEnabled ? 'Mute' : 'Unmute',
              on: session.micEnabled,
              onTap: c.toggleMic,
              menu: [
                _MenuEntry(
                  'standard',
                  Icons.mic_none_rounded,
                  'Standard mic${session.micMode == CallMicMode.standard ? '  ✓' : ''}',
                ),
                _MenuEntry(
                  'isolation',
                  Icons.graphic_eq_rounded,
                  'Voice isolation${session.micMode == CallMicMode.isolation ? '  ✓' : ''}',
                ),
                _MenuEntry(
                  'speaker',
                  Icons.volume_up_rounded,
                  session.speakerOn ? 'Speaker off' : 'Speaker on',
                ),
              ],
              onMenu: (v) {
                if (v == 'standard') c.setMicMode(CallMicMode.standard);
                if (v == 'isolation') c.setMicMode(CallMicMode.isolation);
                if (v == 'speaker') c.toggleSpeaker();
              },
            ),
            const Spacer(),
            PopupMenuButton<String>(
              tooltip: 'React',
              color: const Color(0xFF2B2B2B),
              position: PopupMenuPosition.over,
              offset: const Offset(0, -60),
              onSelected: c.sendReaction,
              itemBuilder: (_) => [
                PopupMenuItem<String>(
                  enabled: false,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final e in _quick)
                        InkWell(
                          onTap: () {
                            Navigator.pop(context);
                            c.sendReaction(e);
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Text(
                              e,
                              style: const TextStyle(fontSize: 22),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              child: const _ToolIcon(icon: Icons.emoji_emotions_outlined),
            ),
            _ToolIcon(
              icon: session.screenShare
                  ? Icons.stop_screen_share_outlined
                  : Icons.screen_share_outlined,
              tooltip: session.screenShare ? 'Stop sharing' : 'Share screen',
              selected: session.screenShare,
              onTap: () async {
                final ok = await c.toggleScreenShare();
                if (!ok && context.mounted)
                  showSnack(
                    context,
                    'Screen sharing is not available on this device.',
                    error: true,
                  );
              },
            ),
            _ToolIcon(
              icon: Icons.person_add_alt_1_rounded,
              tooltip: 'Add people',
              onTap: () => c.addParticipant(context),
            ),
            if (scope.canChat)
              _ToolIcon(
                icon: Icons.chat_bubble_rounded,
                tooltip: scope.chatOpen ? 'Hide chat' : 'Chat',
                selected: scope.chatOpen,
                onTap: scope.onToggleChat,
              ),
            const Spacer(),
            Tooltip(
              message: 'End call',
              child: Material(
                color: const Color(0xFFF0284A),
                borderRadius: BorderRadius.circular(20),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: c.hangUp,
                  child: const SizedBox(
                    width: 64,
                    height: 36,
                    child: Icon(
                      Icons.call_end_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuEntry {
  const _MenuEntry(this.value, this.icon, this.label);
  final String value;
  final IconData icon;
  final String label;
}

/// Camera / mic: the toggle and a small arrow for its options, in one pill.
/// Off: the pill turns light grey (WhatsApp), so the state is clear.
class _ToolPill extends StatelessWidget {
  const _ToolPill({
    required this.icon,
    required this.tooltip,
    required this.on,
    required this.onTap,
    required this.menu,
    required this.onMenu,
  });
  final IconData icon;
  final String tooltip;
  final bool on;
  final VoidCallback onTap;
  final List<_MenuEntry> menu;
  final ValueChanged<String> onMenu;

  @override
  Widget build(BuildContext context) {
    final bg = on ? const Color(0xFF2E2E2E) : const Color(0xFFD9D9D9);
    final fg = on ? Colors.white : Colors.black87;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: tooltip,
            child: InkWell(
              onTap: onTap,
              child: SizedBox(
                width: 40,
                height: 36,
                child: Icon(icon, size: 19, color: fg),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Options',
            color: const Color(0xFF2B2B2B),
            position: PopupMenuPosition.over,
            offset: const Offset(0, -12),
            onSelected: onMenu,
            itemBuilder: (_) => [
              for (final m in menu)
                PopupMenuItem<String>(
                  value: m.value,
                  child: Row(
                    children: [
                      Icon(m.icon, size: 18, color: Colors.white70),
                      const SizedBox(width: 10),
                      Text(
                        m.label,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
            ],
            child: SizedBox(
              width: 22,
              height: 36,
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: fg.withValues(alpha: 0.8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ToolIcon extends StatelessWidget {
  const _ToolIcon({
    required this.icon,
    this.tooltip,
    this.onTap,
    this.selected = false,
  });
  final IconData icon;
  final String? tooltip;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final button = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Material(
        color: selected ? const Color(0xFF3A3A3A) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 36,
            child: Icon(icon, size: 20, color: Colors.white),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

// ── Noise suppression sheet (accessible from the in-call More menu) ──────────
class _NoiseSheet extends ConsumerWidget {
  const _NoiseSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final noise = ref.watch(callNoiseSettingsProvider);
    void set(CallNoiseSettings v) =>
        ref.read(callNoiseSettingsProvider.notifier).set(v);

    Widget row(
      String title,
      String sub,
      bool val,
      ValueChanged<bool> onChange,
    ) => SwitchListTile.adaptive(
      value: val,
      onChanged: onChange,
      title: Text(title, style: const TextStyle(color: Colors.white)),
      subtitle: Text(
        sub,
        style: const TextStyle(color: Colors.white54, fontSize: 12.5),
      ),
    );

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        padding: const EdgeInsets.fromLTRB(0, 18, 0, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1C1C1E),
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                'Call audio',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            row(
              'Noise suppression',
              'Filter background noise',
              noise.noiseSuppression,
              (v) => set(
                CallNoiseSettings(
                  noiseSuppression: v,
                  echoCancellation: noise.echoCancellation,
                  autoGain: noise.autoGain,
                  highPass: noise.highPass,
                ),
              ),
            ),
            row(
              'Echo cancellation',
              'Prevent feedback from your speaker',
              noise.echoCancellation,
              (v) => set(
                CallNoiseSettings(
                  noiseSuppression: noise.noiseSuppression,
                  echoCancellation: v,
                  autoGain: noise.autoGain,
                  highPass: noise.highPass,
                ),
              ),
            ),
            row(
              'Auto adjust volume',
              'Keep your voice level even when you move',
              noise.autoGain,
              (v) => set(
                CallNoiseSettings(
                  noiseSuppression: noise.noiseSuppression,
                  echoCancellation: noise.echoCancellation,
                  autoGain: v,
                  highPass: noise.highPass,
                ),
              ),
            ),
            row(
              'High-pass filter',
              'Cut low-frequency rumble (desk, fan)',
              noise.highPass,
              (v) => set(
                CallNoiseSettings(
                  noiseSuppression: noise.noiseSuppression,
                  echoCancellation: noise.echoCancellation,
                  autoGain: noise.autoGain,
                  highPass: v,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Text(
                'Takes effect from the next call.',
                style: TextStyle(color: Colors.white38, fontSize: 12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Switch device button ──────────────────────────────────────────────────────

/// Shown in the call top bar when the user is on a companion device (or their
/// primary phone while a companion is active). Tapping it shows the animated
/// confirmation modal and then moves the call to this device.
class _SwitchDeviceButton extends ConsumerWidget {
  const _SwitchDeviceButton({required this.session, required this.isCompanion});
  final CallSession session;
  final bool isCompanion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.read(callControllerProvider.notifier);
    // Label changes depending on which device we're on.
    final label = isCompanion ? 'Switch to this device' : 'Move call here';
    final icon = isCompanion ? Icons.smartphone_rounded : Icons.devices_rounded;

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 500),
      curve: Curves.elasticOut,
      builder: (ctx, v, child) => Transform.scale(scale: v, child: child),
      child: GestureDetector(
        onTap: () async {
          final confirmed = await showCallSwitchModal(
            context,
            otherName: session.otherName,
            otherPhotoPath: session.otherPhotoPath,
            fromCompanion: isCompanion,
          );
          if (confirmed && context.mounted) {
            await c.switchToThisDevice(context);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF6C63FF), Color(0xFF4ECDC4)],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF6C63FF).withValues(alpha: 0.4),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: Colors.white),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
