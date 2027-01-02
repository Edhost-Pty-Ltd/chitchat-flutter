
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../calls/providers/call_controller.dart';
import '../../../core/widgets/state_views.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/meeting_repository.dart';
import '../widgets/meeting_share.dart';
import '../../chats/widgets/location_card.dart';

/// Meeting details (RN meeting detail sheet). Joining opens the meeting in
/// the browser (chitchat-meetings.netlify.app); there is no in-app meeting room.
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

  /// Once only: confirm. Repeating: this one, or this and all later ones.
  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(meetingRepositoryProvider);
    if (!meeting.repeats || meeting.seriesStopped) {
      final ok = await confirm(context, title: 'Cancel this meeting?', message: 'Invitees will not be able to join.', confirmLabel: 'Cancel meeting', destructive: true);
      if (ok && context.mounted) await runWithProgress(context, () => repo.cancel(meeting.id));
      return;
    }
    final v = await showChoiceSheet<bool>(
      context,
      title: 'Cancel repeating meeting',
      message: meeting.repeatLabel,
      choices: const [
        Choice(false, 'Only this meeting', icon: Icons.event_busy_outlined),
        Choice(true, 'This and all following', icon: Icons.event_repeat_rounded, destructive: true),
      ],
    );
    if (v != null && context.mounted) await runWithProgress(context, () => repo.cancel(meeting.id, series: v));
  }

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
          if (meeting.repeats)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_repeat_rounded),
              title: Text(meeting.repeatLabel ?? 'Repeating meeting'),
              subtitle: Text(meeting.seriesStopped
                  ? 'No longer repeating'
                  : 'Each meeting is added to everyone\'s calendar a day before, with reminders from ChitChat Calendar.'),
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
                    if (!meeting.ended && !past) ...[
            // In the app: the native call screen, where sharing the phone's
            // screen works (phone browsers cannot share the screen).
            FilledButton.icon(
              onPressed: () async {
                try {
                  await ref.read(callControllerProvider.notifier).joinMeetingRoom(meeting.id, title: meeting.title);
                } catch (e) {
                  if (context.mounted) showError(context, e);
                }
              },
              icon: const Icon(Icons.videocam_rounded),
              label: Text(live ? 'Join in the app' : 'Join early in the app'),
            ),
            Gap.h8,
            // The browser meeting (chitchat-meetings.netlify.app) has the chat,
            // people panel and host controls.
            OutlinedButton.icon(
              onPressed: () => openMeetingInBrowser(context, ref, meeting.id),
              icon: const Icon(Icons.open_in_browser_rounded),
              label: Text(meeting.inPerson ? 'Join online in browser' : (live ? 'Join in browser' : 'Join early in browser')),
            ),
          ],
          if (organizer && meeting.status == 'scheduled' && !live) ...[
            Gap.h8,
            OutlinedButton.icon(
              onPressed: () => _cancel(context, ref),
              icon: const Icon(Icons.event_busy_outlined),
              label: const Text('Cancel meeting'),
            ),
          ],
          // Live or over: the series can still be stopped from here.
          if (organizer && meeting.repeats && !meeting.seriesStopped && (live || meeting.status != 'scheduled')) ...[
            Gap.h8,
            OutlinedButton.icon(
              onPressed: () async {
                final ok = await confirm(context, title: 'Stop repeating?', message: 'Later meetings in this series are cancelled and everyone stops getting reminders for them.', confirmLabel: 'Stop repeating', destructive: true);
                if (ok && context.mounted) await runWithProgress(context, () => ref.read(meetingRepositoryProvider).cancel(meeting.id, series: true));
              },
              icon: const Icon(Icons.event_repeat_rounded),
              label: const Text('Stop repeating'),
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
