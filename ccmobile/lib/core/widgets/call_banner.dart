import 'dart:async';

import '../../features/calls/screens/call_screen.dart' show callStatusLabel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/calls/providers/call_controller.dart';
import '../../features/chats/providers/voice_playback.dart';
import '../../features/chats/widgets/voice_playback_strip.dart';
import '../../features/calls/widgets/floating_call.dart';
import 'connection_pill.dart';
import '../routing/routes.dart';
import '../../features/chats/data/active_trips.dart';
import '../../features/chats/data/live_location.dart';
import '../../features/chats/widgets/ongoing_cards.dart' show TripStrip;

/// Height of the in-call strip below the status bar.
const kCallBannerHeight = 56.0;

const _green = Color(0xFF25D366);

/// Wraps the whole app (MaterialApp.builder). While a call is minimised it
/// shows the black call strip under the status bar (mute · "📞 Name - 0:09"
/// · end) and the app below it as a rounded card, like WhatsApp. The strip
/// stays on every screen; tapping it reopens the call.
class ActiveCallFrame extends ConsumerWidget {
  const ActiveCallFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minimised = ref.watch(callControllerProvider.select((s) => s != null && s.phase != CallPhase.ended && s.minimized));
    final video = ref.watch(callControllerProvider.select((s) => s?.isVideo ?? false));
    // In the phone's picture-in-picture window: only the other person.
    if (ref.watch(inPipProvider)) {
      final session = ref.watch(callControllerProvider);
      if (session != null && session.live) {
        return Material(color: Colors.black, child: RemoteVideoView(session: session));
      }
    }
    // A minimised video call floats as a window (WhatsApp); voice calls get
    // the strip at the top.
    final floating = minimised && video;
    final call = minimised && !video;
    // A voice note playing outside its chat gets the same spot (the call
    // strip wins if both are active).
    final voice = !call && ref.watch(voicePlaybackProvider.select((s) => s.showStrip));
        // A live location / trip going on: a slim bar on every screen except the
    // chats list (which shows the full trip tiles).
    final trips = ref.watch(activeTripsProvider).value ?? const [];
    final tripLive = trips.isNotEmpty && (ref.watch(liveLocationProvider(trips.first.key)).value?.active ?? false);
    final router = ref.watch(goRouterProvider);
    return ListenableBuilder(
      listenable: router.routerDelegate,
      builder: (context, _) {
        final onChats = router.routerDelegate.currentConfiguration.uri.path == Routes.chats;
        final trip = !call && !voice && tripLive && !onChats;
        return _frame(context, child: child, call: call, voice: voice, trip: trip, floating: floating);
      },
    );
  }

  Widget _frame(BuildContext context, {required Widget child, required bool call, required bool voice, required bool trip, required bool floating}) {
    final strip = call || voice || trip;
    final brightness = Theme.of(context).brightness;
    // Same tree either way, so screens keep their state when it toggles.
    // Material: this sits above every Scaffold, so the strip's text needs
    // its own text style (otherwise Flutter's yellow "no Material" underline).
    final frame = Material(
      color: voice ? voiceStripColour(brightness) : Colors.black,
      child: Column(children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
                    child: call
              ? const _CallStrip()
              : voice
                  ? const VoicePlaybackStrip()
                  : trip
                      ? const TripStrip()
                      : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.vertical(top: Radius.circular(call ? 22 : 0)),
            child: strip
                // The strip already covers the status bar.
                ? MediaQuery.removePadding(context: context, removeTop: true, child: ConnectionPillOverlay(child: child))
                : ConnectionPillOverlay(child: child),
          ),
        ),
      ]),
    );
    return Stack(children: [
      Positioned.fill(child: frame),
      if (floating) const FloatingVideoCall(),
    ]);
  }
}

class _CallStrip extends ConsumerStatefulWidget {
  const _CallStrip();
  @override
  ConsumerState<_CallStrip> createState() => _CallStripState();
}

class _CallStripState extends ConsumerState<_CallStrip> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(callControllerProvider);
    if (session == null) return const SizedBox(width: double.infinity);
    final c = ref.read(callControllerProvider.notifier);
    // Same words as the call screen (callStatusLabel).
    final tail = callStatusLabel(session, DateTime.now());
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: kCallBannerHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            _StripButton(
              colour: const Color(0xFF1F1F1F),
              icon: session.micEnabled ? Icons.mic_none_rounded : Icons.mic_off_rounded,
              label: session.micEnabled ? 'Mute' : 'Unmute',
              onTap: c.toggleMic,
            ),
            Expanded(
              child: Semantics(
                button: true,
                label: 'Return to call',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: c.reopen,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(session.isVideo ? Icons.videocam_rounded : Icons.call_rounded, color: _green, size: 18),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '${session.otherName} - $tail',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _green, fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            _StripButton(colour: const Color(0xFFF0284A), icon: Icons.call_end_rounded, label: 'End call', onTap: c.hangUp),
          ]),
        ),
      ),
    );
  }
}

class _StripButton extends StatelessWidget {
  const _StripButton({required this.colour, required this.icon, required this.label, required this.onTap});
  final Color colour;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  // Semantics, not Tooltip: this strip sits above the Navigator, where
  // there is no Overlay for a tooltip to use.
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: colour,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Icon(icon, color: Colors.white, size: 22)),
          ),
        ),
      );
}
