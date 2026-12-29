import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/avatar.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../domain/chat_models.dart';
import '../providers/voice_playback.dart';
import 'voice_note.dart' show VoicePlayback;

/// Height of the voice-note strip below the status bar.
const kVoiceStripHeight = 48.0;

/// Strip background: the app frame paints the status bar area with it too.
Color voiceStripColour(Brightness b) => b == Brightness.dark ? const Color(0xFF1C1C1E) : const Color(0xFFF2F2F7);

/// WhatsApp's "now playing" bar while a voice note plays outside its chat:
/// play/pause · sender avatar with mic + name (tap opens the chat) · ✕, with
/// the note's progress along the bottom. Sits above the Navigator, so it
/// uses Semantics instead of Tooltips.
class VoicePlaybackStrip extends ConsumerWidget {
  const VoicePlaybackStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(voicePlaybackProvider.select((s) => s.current));
    if (m == null) return const SizedBox(width: double.infinity);
    final playing = ref.watch(voicePlaybackProvider.select((s) => s.playing));
    final c = ref.read(voicePlaybackProvider.notifier);
    final mine = m.senderId == ref.watch(currentUidProvider);
    final name = mine ? 'You' : ref.watch(displayNameProvider(m.senderId));
    final photo = ref.watch(userProfileProvider(m.senderId)).value?.photoPath;
    final brightness = Theme.of(context).brightness;
    final fg = brightness == Brightness.dark ? Colors.white : Colors.black;

    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: kVoiceStripHeight,
        child: Stack(children: [
          Row(children: [
            _StripIcon(
              icon: playing ? Ionicons.pause : Ionicons.play,
              label: playing ? 'Pause voice message' : 'Play voice message',
              colour: fg,
              size: 26,
              onTap: c.toggle,
            ),
            Expanded(
              child: Semantics(
                button: true,
                label: 'Open chat with $name',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => ref.read(goRouterProvider).push(Routes.chat(m.chatId)),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    SizedBox(
                      width: 34,
                      height: 30,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Avatar(name: name, photoPath: photo, size: 28),
                        Positioned(
                          right: 0,
                          bottom: -1,
                          child: Icon(m.type == MessageType.file ? Ionicons.musicalNotes : Ionicons.mic, size: 15, color: fg),
                        ),
                      ]),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: fg, fontSize: 16, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
            _StripIcon(
              icon: Ionicons.closeCircleOutline,
              label: 'Stop voice message',
              colour: fg,
              size: 28,
              onTap: c.stop,
            ),
          ]),
          Positioned(left: 0, right: 0, bottom: 0, child: _Progress(colour: fg)),
        ]),
      ),
    );
  }
}

/// Played share of the current note, as a thin line along the bottom.
class _Progress extends StatelessWidget {
  const _Progress({required this.colour});
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final player = VoicePlayback.player;
    return StreamBuilder<Duration>(
      stream: player.positionStream,
      builder: (context, snap) {
        final total = player.duration?.inMilliseconds ?? 0;
        final done = player.processingState == ProcessingState.completed;
        final ratio = total == 0 || done ? 0.0 : ((snap.data?.inMilliseconds ?? 0) / total).clamp(0.0, 1.0);
        return Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: ratio,
            child: Container(height: 2, color: colour),
          ),
        );
      },
    );
  }
}

class _StripIcon extends StatelessWidget {
  const _StripIcon({required this.icon, required this.label, required this.colour, required this.size, required this.onTap});
  final IconData icon;
  final String label;
  final Color colour;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: SizedBox(width: 56, height: kVoiceStripHeight, child: Icon(icon, color: colour, size: size)),
        ),
      );
}
