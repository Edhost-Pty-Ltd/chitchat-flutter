import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/meeting_repository.dart';
import '../widgets/meeting_share.dart';
import '../../../core/platform/platform_info.dart';
import '../../chats/widgets/location_card.dart';

/// Meeting details (RN meeting detail sheet) with Join for the room.
class MeetingScreen extends ConsumerWidget {
  const MeetingScreen({super.key, required this.meetingId});

  final String meetingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meeting = ref.watch(meetingProvider(meetingId));
    return Scaffold(
      appBar: AppBar(title: const Text('Meeting')),
      body: AsyncValueView(
        value: meeting,
        onRetry: () => ref.invalidate(meetingProvider(meetingId)),
        isEmpty: (m) => m == null,
        empty: const EmptyState(icon: Icons.event_busy_outlined, title: 'Meeting not found', message: 'It may have been removed, or you were not invited.'),
        data: (m) => _Details(meeting: m!),
      ),
    );
  }
}

class _Details extends ConsumerWidget {
  const _Details({required this.meeting});

  final Meeting meeting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider);
    final organizer = meeting.organizerId == me;
    final live = meeting.isLive();
    final past = meeting.isPast();
    final theme = Theme.of(context);
    final time = DateFormat.jm();
    final status = meeting.cancelled
        ? 'Cancelled'
        : meeting.status == 'expired'
        ? 'Expired'
        : meeting.ended
        ? 'Ended'
        : live
            ? 'In progress'
            : past
                ? 'Completed'
                : 'Upcoming';
    return ContentWidth(
      child: ListView(
        padding: const EdgeInsets.all(Gap.lg),
        children: [
          Text(meeting.title, style: theme.textTheme.headlineSmall),
          Gap.h8,
          Wrap(spacing: Gap.sm, children: [
            Chip(label: Text(status), backgroundColor: live ? AppColors.success.withValues(alpha: 0.15) : null),
            if (organizer) const Chip(label: Text('You organized this')),
          ]),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(DateFormat.yMMMMEEEEd().format(meeting.startsAt)),
            subtitle: Text('${time.format(meeting.startsAt)} – ${time.format(meeting.endsAt)} · ${meeting.duration.inMinutes} min'),
          ),
          // Picked on the map: the place, with directions on tap.
          if (meeting.inPerson && meeting.lat != null && meeting.lng != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 4),
              child: LocationCard(
                lat: meeting.lat!,
                lng: meeting.lng!,
                name: meeting.locationName ?? 'Meeting place',
                address: meeting.locationAddress,
                width: double.infinity,
                mapHeight: 170,
              ),
            ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(meeting.inPerson ? Icons.location_on_outlined : Icons.videocam_outlined),
            title: Text(meeting.inPerson ? (meeting.locationName ?? 'In person') : 'Virtual meeting'),
            subtitle: meeting.inPerson && meeting.locationAddress != null ? Text(meeting.locationAddress!) : null,
            trailing: meeting.inPerson && (meeting.locationAddress ?? meeting.locationName) != null
                ? IconButton(
                    tooltip: 'Directions',
                    icon: const Icon(Icons.directions_outlined),
                    onPressed: () => meeting.lat != null && meeting.lng != null
                        // The exact pin, in the phone's maps app.
                        ? openInMaps(lat: meeting.lat!, lng: meeting.lng!, label: meeting.locationName)
                        : launchUrl(
                            Uri.parse('https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(meeting.locationAddress ?? meeting.locationName!)}'),
                            mode: LaunchMode.externalApplication,
                          ),
                  )
                : null,
          ),
          if (meeting.notes.isNotEmpty) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.notes), title: Text(meeting.notes)),
          if (meeting.description.isNotEmpty && meeting.description != meeting.notes)
            ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.subject), title: Text(meeting.description)),
          if (!meeting.ended) MeetingInviteCard(meeting: meeting, host: meeting.isHost(me)),
          Gap.h8,
          if (!meeting.ended && !past)
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => MeetingRoomScreen(meeting: meeting),
              )),
              icon: const Icon(Icons.video_call_outlined),
              label: Text(meeting.inPerson ? 'Join online instead' : (live ? 'Join meeting' : 'Join early')),
            ),
          if (organizer && meeting.status == 'scheduled' && !live) ...[
            Gap.h8,
            OutlinedButton.icon(
              onPressed: () async {
                final ok = await confirm(context, title: 'Cancel this meeting?', message: 'Invitees will not be able to join.', confirmLabel: 'Cancel meeting', destructive: true);
                if (ok && context.mounted) await runWithProgress(context, () => ref.read(meetingRepositoryProvider).cancel(meeting.id));
              },
              icon: const Icon(Icons.event_busy_outlined),
              label: const Text('Cancel meeting'),
            ),
          ],
          if (organizer && !meeting.ended) ...[
            Gap.h8,
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () async {
                final ok = await confirm(context, title: 'End meeting for everyone?', message: 'Nobody will be able to join after this.', confirmLabel: 'End meeting', destructive: true);
                if (ok && context.mounted) await runWithProgress(context, () => ref.read(meetingRepositoryProvider).end(meeting.id));
              },
              icon: const Icon(Icons.call_end),
              label: const Text('End meeting'),
            ),
          ],
          SectionHeader('PARTICIPANTS (${meeting.participants.length})'),
          for (final uid in meeting.participants)
            Consumer(builder: (context, ref, _) {
              final name = ref.watch(displayNameProvider(uid));
              final photo = ref.watch(userProfileProvider(uid)).value?.photoPath;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Avatar(name: name, photoPath: photo, size: 40),
                title: Text(uid == me ? 'You' : (name.isEmpty ? 'Participant' : name)),
                trailing: uid == meeting.organizerId ? const Chip(label: Text('Organizer'), visualDensity: VisualDensity.compact) : null,
              );
            }),
        ],
      ),
    );
  }
}

/// LiveKit room `meeting_<id>`; the liveKitToken function only issues a
/// token to participants of a meeting that has not ended.
class MeetingRoomScreen extends ConsumerStatefulWidget {
  const MeetingRoomScreen({super.key, required this.meeting});

  final Meeting meeting;

  @override
  ConsumerState<MeetingRoomScreen> createState() => _MeetingRoomScreenState();
}

class _MeetingRoomScreenState extends ConsumerState<MeetingRoomScreen> {
  Room? _room;
  EventsListener<RoomEvent>? _events;
  Object? _error;
  bool _connecting = true;
  bool _mic = true;
  bool _camera = false;
  bool _speaker = true;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      // Desktop: no permission_handler plugin; the OS asks when the mic opens.
      final micOk = PlatformInfo.isDesktop || (await Permission.microphone.request()).isGranted;
      // Android 12+: needed to route audio to Bluetooth headsets. Refusing
      // only keeps audio on the phone, so the result is not checked.
      if (PlatformInfo.isAndroid) await Permission.bluetoothConnect.request();
      if (!micOk) throw Exception('Allow microphone access to join the meeting.');
      final token = await ref.read(functionsApiProvider).liveKitToken(widget.meeting.room ?? 'meeting_${widget.meeting.id}');
      final room = Room(roomOptions: const RoomOptions(adaptiveStream: true, dynacast: true));
      _events = room.createListener()
        ..on<ParticipantConnectedEvent>((_) => _refresh())
        ..on<ParticipantDisconnectedEvent>((_) => _refresh())
        ..on<TrackSubscribedEvent>((_) => _refresh())
        ..on<TrackUnsubscribedEvent>((_) => _refresh())
        ..on<TrackMutedEvent>((_) => _refresh())
        ..on<TrackUnmutedEvent>((_) => _refresh())
        ..on<RoomDisconnectedEvent>((e) {
          if (mounted && e.reason != DisconnectReason.clientInitiated) {
            showSnack(context, 'You left the meeting');
            Navigator.of(context).maybePop();
          }
        });
      await room.connect(token.url, token.token);
      await room.localParticipant?.setMicrophoneEnabled(_mic);
      await AudioManager.instance.setSpeakerOutputPreferred(_speaker, force: true);
      await WakelockPlus.enable();
      if (!mounted) {
        await room.disconnect();
        return;
      }
      setState(() => _room = room);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _events?.dispose();
    _room?.disconnect();
    _room?.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  Future<void> _toggleCamera() async {
    if (!_camera) {
      final camOk = PlatformInfo.isDesktop || (await Permission.camera.request()).isGranted;
      if (!camOk) {
        if (mounted) showSnack(context, 'Allow camera access to turn on video.', error: true);
        return;
      }
    }
    setState(() => _camera = !_camera);
    await _room?.localParticipant?.setCameraEnabled(_camera);
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    return Scaffold(
      backgroundColor: const Color(0xFF0B1220),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(widget.meeting.title),
      ),
      body: SafeArea(
        child: _connecting
            ? const Center(child: CircularProgressIndicator.adaptive(valueColor: AlwaysStoppedAnimation<Color>(Colors.white)))
            : _error != null || room == null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(Gap.xl),
                      child: ErrorView(error: _error ?? 'Could not join the meeting', onRetry: _connect),
                    ),
                  )
                : Column(children: [
                    if (widget.meeting.isHost(ref.watch(currentUidProvider))) _WaitingRoom(meetingId: widget.meeting.id),
                    Expanded(child: _Grid(room: room)),
                    Padding(
                      padding: const EdgeInsets.all(Gap.lg),
                      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                        _RoundButton(
                          icon: _mic ? Icons.mic : Icons.mic_off,
                          label: _mic ? 'Mute' : 'Unmute',
                          onTap: () async {
                            setState(() => _mic = !_mic);
                            await room.localParticipant?.setMicrophoneEnabled(_mic);
                          },
                        ),
                        _RoundButton(icon: _camera ? Icons.videocam : Icons.videocam_off, label: 'Video', onTap: _toggleCamera),
                        _RoundButton(
                          icon: _speaker ? Icons.volume_up : Icons.hearing,
                          label: _speaker ? 'Speaker' : 'Earpiece',
                          onTap: () async {
                            setState(() => _speaker = !_speaker);
                            await AudioManager.instance.setSpeakerOutputPreferred(_speaker, force: true);
                          },
                        ),
                        _RoundButton(icon: Icons.call_end, label: 'Leave', color: AppColors.danger, onTap: () => Navigator.of(context).pop()),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid({required this.room});

  final Room room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = <Participant>[if (room.localParticipant != null) room.localParticipant!, ...room.remoteParticipants.values];
    return GridView.count(
      padding: const EdgeInsets.all(Gap.sm),
      crossAxisCount: people.length <= 2 ? 1 : 2,
      childAspectRatio: people.length <= 2 ? 16 / 10 : 3 / 4,
      mainAxisSpacing: Gap.sm,
      crossAxisSpacing: Gap.sm,
      children: [
        for (final p in people)
          Builder(builder: (context) {
            // Local publications are never "subscribed"; remote ones must be.
            final video = (p is LocalParticipant
                ? p.videoTrackPublications.where((t) => !t.muted).firstOrNull?.track
                : p.videoTrackPublications.where((t) => t.subscribed && !t.muted).firstOrNull?.track) as VideoTrack?;
            // Web guests have no profile: LiveKit carries the name they entered.
            final name = p is LocalParticipant ? 'You' : (p.name.isNotEmpty ? p.name : ref.watch(displayNameProvider(p.identity)));
            return ClipRRect(
              borderRadius: BorderRadius.circular(Radii.md),
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: const Color(0xFF1B2640), child: video == null ? Center(child: Avatar(name: name, size: 72)) : VideoTrackRenderer(video, fit: VideoViewFit.cover)),
                Positioned(
                  left: Gap.sm,
                  bottom: Gap.sm,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: Gap.sm, vertical: 2),
                    decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (p.isMicrophoneEnabled() == false) const Icon(Icons.mic_off, size: 14, color: Colors.white),
                      Text(' $name', style: const TextStyle(color: Colors.white)),
                    ]),
                  ),
                ),
              ]),
            );
          }),
      ],
    );
  }
}

/// Hosts: people waiting to join from the web (Admit / Deny).
class _WaitingRoom extends ConsumerWidget {
  const _WaitingRoom({required this.meetingId});
  final String meetingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(_waitingProvider(meetingId)).value ?? const [];
    if (waiting.isEmpty) return const SizedBox.shrink();
    final repo = ref.read(meetingRepositoryProvider);
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.sm, Gap.sm, Gap.sm, 0),
      padding: const EdgeInsets.all(Gap.sm),
      decoration: BoxDecoration(color: const Color(0xFF1B2640), borderRadius: BorderRadius.circular(Radii.md)),
      child: Column(children: [
        for (final r in waiting.take(3))
          Row(children: [
            Avatar(name: r.displayName, size: 32),
            const SizedBox(width: Gap.sm),
            Expanded(
              child: Text('${r.displayName}${r.guest ? ' (guest)' : ''} wants to join',
                  style: const TextStyle(color: Colors.white), overflow: TextOverflow.ellipsis),
            ),
            TextButton(
              onPressed: () => runWithProgress(context, () => repo.respond(meetingId, r.id, admit: false)),
              child: const Text('Deny', style: TextStyle(color: Colors.white70)),
            ),
            FilledButton(
              onPressed: () => runWithProgress(context, () => repo.respond(meetingId, r.id, admit: true)),
              child: const Text('Admit'),
            ),
          ]),
        if (waiting.length > 3)
          Text('+${waiting.length - 3} more waiting', style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]),
    );
  }
}

final _waitingProvider = StreamProvider.autoDispose.family<List<JoinRequest>, String>(
  (ref, id) => ref.watch(meetingRepositoryProvider).watchWaiting(id),
);

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, required this.onTap, this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        IconButton.filled(
          onPressed: onTap,
          iconSize: 28,
          style: IconButton.styleFrom(backgroundColor: color ?? Colors.white24, foregroundColor: Colors.white, padding: const EdgeInsets.all(14)),
          icon: Icon(icon),
        ),
        Gap.h4,
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ]);
}
