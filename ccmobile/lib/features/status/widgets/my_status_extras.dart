import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../../media/widgets/storage_image.dart';
import '../data/status_drafts.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../domain/status_stickers.dart';
import '../screens/status_composer_screen.dart';
import 'schedule_sheet.dart';

/// "Last 7 days" on My status: views, reach, replies, reactions, link taps
/// and poll/question activity across my statuses (live and archived).
/// Business accounts see it as a header card, everyone else as a compact row.
class StatusWeekCard extends ConsumerWidget {
  const StatusWeekCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final week = ref.watch(statusWeekProvider).value;
    if (week == null || week.posts == 0) return const SizedBox.shrink();
    final business = ref.watch(brandProvider).isBusiness;
    final theme = Theme.of(context);
    final s = week.stats;
    final reach = StatusStats.reach(s.views, week.audience);

    Widget cell(String value, String label) => Expanded(
          child: Column(children: [
            Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            Text(label, style: theme.textTheme.bodySmall),
          ]),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
      child: Container(
        padding: const EdgeInsets.all(Gap.lg),
        decoration: BoxDecoration(
          color: business ? theme.colorScheme.primary.withValues(alpha: 0.1) : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(Radii.lg),
          border: business ? Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.3)) : null,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.insights_rounded, size: 20, color: theme.colorScheme.primary),
            Gap.w8,
            Text('Last 7 days', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const Spacer(),
            Text('${week.posts} ${week.posts == 1 ? 'status' : 'statuses'}', style: theme.textTheme.bodySmall),
          ]),
          Gap.h12,
          Row(children: [
            cell('${s.views}', 'Views'),
            cell(week.audience == 0 ? '-' : '${(reach * 100).round()}%', 'Reach'),
            cell('${s.replies}', 'Replies'),
            cell('${s.reactions}', 'Reactions'),
          ]),
          if (business || s.linkTaps > 0 || s.votes > 0 || s.answers > 0) ...[
            Gap.h12,
            Row(children: [
              cell('${s.linkTaps}', 'Link taps'),
              cell('${s.votes}', 'Poll votes'),
              cell('${s.answers}', 'Answers'),
              const Expanded(child: SizedBox.shrink()),
            ]),
          ],
        ]),
      ),
    );
  }
}

/// Statuses waiting to go up: change the time, or cancel.
class ScheduledStatusSection extends ConsumerWidget {
  const ScheduledStatusSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(scheduledStatusesProvider).value ?? const <ScheduledStatus>[];
    if (list.isEmpty) return const SizedBox.shrink();
    return GroupedSection(
      header: 'Scheduled',
      children: [for (final s in list) _ScheduledRow(item: s)],
    );
  }
}

class _ScheduledRow extends ConsumerWidget {
  const _ScheduledRow({required this.item});
  final ScheduledStatus item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final uid = ref.watch(currentUidProvider);
    Future<void> menu() async {
      final v = await showChoiceSheet<String>(
        context,
        title: 'Posts ${scheduleLabel(item.publishAt)}',
        choices: const [
          Choice('time', 'Edit time', icon: Icons.schedule_rounded),
          Choice('cancel', 'Cancel scheduled status', icon: Icons.delete_outline_rounded, destructive: true),
        ],
      );
      if (!context.mounted || uid == null || v == null) return;
      final repo = ref.read(statusRepositoryProvider);
      if (v == 'time') {
        final at = await showScheduleSheet(context, initial: item.publishAt, confirmLabel: 'Save time');
        if (at != null && context.mounted) await runWithProgress(context, () => repo.reschedule(uid, item.id, at));
      } else {
        final ok = await confirm(
          context,
          title: 'Cancel this status?',
          message: 'It will not be posted. The photo or text is deleted.',
          confirmLabel: 'Cancel status',
          destructive: true,
        );
        if (ok && context.mounted) await runWithProgress(context, () => repo.cancelScheduled(uid, item.id));
      }
    }

    return ListTile(
      leading: SizedBox(
        width: 48,
        height: 48,
        child: ClipRRect(borderRadius: BorderRadius.circular(10), child: _SmallThumb(path: item.thumbPath ?? (item.type == StatusType.image ? item.mediaPath : null), colour: item.backgroundColor, text: item.text, type: item.type)),
      ),
      title: Text(scheduleLabel(item.publishAt), style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        [
          _typeLabel(item.type),
          if (item.closeFriends) 'Close friends' else '${item.audienceCount} ${item.audienceCount == 1 ? 'person' : 'people'}',
        ].join(' · '),
        style: theme.textTheme.bodySmall,
      ),
      trailing: IconButton(icon: const Icon(Icons.more_horiz_rounded), tooltip: 'Edit time or cancel', onPressed: menu),
      onTap: menu,
    );
  }
}

String _typeLabel(StatusType t) => switch (t) {
      StatusType.text => 'Text',
      StatusType.image => 'Photo',
      StatusType.video => 'Video',
      StatusType.voice => 'Voice',
    };

class _SmallThumb extends StatelessWidget {
  const _SmallThumb({this.path, this.colour, this.text, required this.type});
  final String? path;
  final int? colour;
  final String? text;
  final StatusType type;

  @override
  Widget build(BuildContext context) {
    if (path != null) return StorageImage(path!, fit: BoxFit.cover);
    return ColoredBox(
      color: Color(colour ?? kStatusColours.first.bg),
      child: Center(
        child: type == StatusType.text
            ? Padding(
                padding: const EdgeInsets.all(4),
                child: Text(text ?? '', maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700)),
              )
            : Icon(type == StatusType.video ? Icons.videocam_rounded : Icons.mic_rounded, color: Colors.white),
      ),
    );
  }
}

/// Drafts saved on this phone: tap to carry on, swipe or menu to delete.
class StatusDraftsSection extends ConsumerWidget {
  const StatusDraftsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drafts = ref.watch(statusDraftsProvider).value ?? const <StatusDraft>[];
    if (drafts.isEmpty) return const SizedBox.shrink();
    return GroupedSection(
      header: 'Drafts',
      footer: 'Saved on this phone only.',
      children: [for (final d in drafts) _DraftRow(draft: d)],
    );
  }
}

class _DraftRow extends ConsumerWidget {
  const _DraftRow({required this.draft});
  final StatusDraft draft;

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    final store = ref.read(statusDraftStoreProvider);
    try {
      final files = await store.copyToTemp(draft);
      if (!context.mounted) return;
      final Widget page = draft.isText
          ? StatusComposerScreen(draft: draft, draftFiles: files)
          : StatusMediaComposer.fromDraft(draft: draft, draftFiles: files);
      await Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => page));
      ref.invalidate(statusDraftsProvider);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isVideo = !draft.isText && ((draft.data['items'] as List?)?.firstOrNull as Map?)?['isVideo'] == true;
    return ListTile(
      leading: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          color: Color(kStatusColours[((draft.data['colour'] as num?)?.toInt() ?? 0).clamp(0, kStatusColours.length - 1)].bg),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(draft.isText ? Icons.text_fields_rounded : (isVideo ? Icons.videocam_rounded : Icons.photo_outlined), color: Colors.white),
      ),
      title: Text(draft.preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('Saved ${chatListStamp(draft.savedAt)}'),
      trailing: IconButton(
        tooltip: 'Delete draft',
        icon: const Icon(Icons.delete_outline_rounded),
        onPressed: () async {
          final ok = await confirm(context, title: 'Delete draft?', message: 'It is removed from this phone.', confirmLabel: 'Delete', destructive: true);
          if (!ok) return;
          await ref.read(statusDraftStoreProvider).delete(draft.id);
          ref.invalidate(statusDraftsProvider);
        },
      ),
      onTap: () => _open(context, ref),
    );
  }
}
