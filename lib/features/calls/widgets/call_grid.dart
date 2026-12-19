import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../profile/data/profile_repository.dart';
import '../providers/call_controller.dart';

/// Grid of everyone on a group call: me, the people connected, and the people
/// still being rung. Up to [maxCallParticipants] tiles.
///
/// Built for 30 people:
/// - Each tile listens to its own LiveKit participant, so speaking, mute and
///   camera changes repaint one tile, not the grid.
/// - Tiles fill the screen while they fit; past that the grid scrolls, and
///   GridView.builder only builds the tiles on screen. A tile that is not
///   built has no video view, so adaptive stream pauses that video, and
///   smaller tiles get a lower-resolution layer.
/// - Each tile repaints on its own (GridView gives every item a
///   RepaintBoundary).
class CallGrid extends StatelessWidget {
  const CallGrid({
    super.key,
    required this.room,
    required this.session,
    required this.myUid,
  });

  final Room? room;
  final CallSession session;
  final String myUid;

  @override
  Widget build(BuildContext context) {
    final local = room?.localParticipant;
    final remotes = room?.remoteParticipants.values.toList() ?? const <RemoteParticipant>[];
    final connected = {for (final r in remotes) r.identity};
    final tiles = <_TileData>[
      _TileData(uid: myUid, participant: local, isLocal: true),
      for (final r in remotes) _TileData(uid: r.identity, participant: r),
      for (final uid in session.participants)
        if (uid != myUid && !connected.contains(uid)) _TileData(uid: uid),
    ].take(maxCallParticipants).toList();

    return LayoutBuilder(builder: (context, box) {
      const gap = 6.0;
      final n = tiles.length;
      final wide = box.maxWidth > box.maxHeight;
      // Columns by count; phones in portrait stay at 2-3 columns so faces
      // remain recognisable.
      var cols = switch (n) {
        <= 1 => 1,
        2 => wide ? 2 : 1,
        <= 4 => 2,
        <= 9 => wide ? 4 : 3,
        _ => wide ? 5 : 3,
      };
      if (box.maxWidth >= 700) cols = math.min(n, cols + 1);
      final rows = (n / cols).ceil();
      final tileW = (box.maxWidth - gap * (cols - 1)) / cols;
      final fitH = (box.maxHeight - gap * (rows - 1)) / rows;
      // Fill the screen while each tile stays a useful size; otherwise scroll
      // with portrait-ish tiles.
      final fits = fitH >= tileW * 0.62;
      final tileH = fits ? fitH : tileW * 1.25;
      return GridView.builder(
        padding: EdgeInsets.zero,
        physics: fits ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
        itemCount: n,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          childAspectRatio: tileW / tileH,
        ),
        itemBuilder: (context, i) {
          final t = tiles[i];
          // GridView already puts each item in its own RepaintBoundary.
          return KeyedSubtree(
            key: ValueKey(t.uid),
            child: _ParticipantTile(
              data: t,
              mirror: t.isLocal && session.frontCamera,
            ),
          );
        },
      );
    });
  }
}

class _TileData {
  const _TileData({required this.uid, this.participant, this.isLocal = false});
  final String uid;

  /// Null while they are still ringing / connecting.
  final Participant? participant;
  final bool isLocal;
}

/// Name for a tile: the name saved in my contacts, else their number, else
/// the name on their profile. Records compare by value, so tiles rebuild only
/// when this actually changes.
final _tileIdentityProvider =
    Provider.autoDispose.family<({String name, String? photo}), String>((ref, uid) {
  final saved = ref.watch(savedNameProvider(uid));
  final profile = ref.watch(userProfileProvider(uid)).value;
  final phone = profile?.phoneNumber;
  final name = (saved != null && saved.isNotEmpty)
      ? saved
      : (phone != null && phone.isNotEmpty)
          ? prettyPhone(phone)
          : (profile?.bestName ?? '');
  return (name: name, photo: profile?.photoPath);
});

class _ParticipantTile extends ConsumerWidget {
  const _ParticipantTile({required this.data, required this.mirror});
  final _TileData data;
  final bool mirror;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final who = ref.watch(_tileIdentityProvider(data.uid));
    final name = data.isLocal ? 'You' : (who.name.isEmpty ? 'Participant' : who.name);
    final p = data.participant;
    if (p == null) {
      return _TileFrame(
        speaking: false,
        background: _AvatarFill(name: who.name, photoPath: who.photo, dim: !data.isLocal),
        label: name,
        // Me before the room connects; everyone else is still being rung.
        status: data.isLocal ? null : 'Ringing...',
      );
    }
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final video = _videoOf(p, data.isLocal);
        return _TileFrame(
          speaking: p.isSpeaking,
          background: video != null
              ? VideoTrackRenderer(
                  video,
                  key: ValueKey(video.sid ?? video.mediaStreamTrack.id),
                  fit: VideoViewFit.cover,
                  mirrorMode: mirror ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off,
                )
              : _AvatarFill(name: who.name, photoPath: who.photo),
          label: name,
          micOff: !p.isMicrophoneEnabled(),
        );
      },
    );
  }

  /// Screen share first, then camera; only tracks that are live and, for
  /// remote people, received.
  static VideoTrack? _videoOf(Participant p, bool local) {
    VideoTrack? pick(TrackSource source) {
      for (final pub in p.videoTrackPublications) {
        if (pub.source != source || pub.muted) continue;
        if (!local && !pub.subscribed) continue;
        final t = pub.track;
        if (t is VideoTrack) return t;
      }
      return null;
    }

    return pick(TrackSource.screenShareVideo) ?? pick(TrackSource.camera);
  }
}

class _TileFrame extends StatelessWidget {
  const _TileFrame({
    required this.speaking,
    required this.background,
    required this.label,
    this.status,
    this.micOff = false,
  });

  final bool speaking;
  final Widget background;
  final String label;
  final String? status;
  final bool micOff;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C1E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: speaking ? const Color(0xFF25D366) : Colors.transparent,
          width: 2.5,
        ),
      ),
      child: Stack(fit: StackFit.expand, children: [
        background,
        Positioned(
          left: 8,
          right: 8,
          bottom: 6,
          child: Row(children: [
            if (micOff) ...[
              const Icon(Icons.mic_off_rounded, size: 15, color: Colors.white),
              const SizedBox(width: 4),
            ],
            Expanded(
              child: Text(
                status == null ? label : '$label · $status',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  shadows: [Shadow(blurRadius: 4, color: Colors.black54)],
                ),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Avatar centred in the tile, sized to it.
class _AvatarFill extends StatelessWidget {
  const _AvatarFill({required this.name, this.photoPath, this.dim = false});
  final String name;
  final String? photoPath;
  final bool dim;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final size = (math.min(box.maxWidth, box.maxHeight) * 0.46).clamp(28.0, 120.0);
          return Center(
            child: Opacity(
              opacity: dim ? 0.55 : 1,
              child: Avatar(name: name.isEmpty ? '?' : name, photoPath: photoPath, size: size),
            ),
          );
        },
      );
}
