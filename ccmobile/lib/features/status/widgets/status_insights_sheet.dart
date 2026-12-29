import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/app_sheet.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../domain/status_stickers.dart';

final _reactionsProvider = StreamProvider.autoDispose.family<List<StatusReaction>, String>(
  (ref, id) => ref.watch(statusRepositoryProvider).watchReactions(id),
);
final _pollVotesProvider = StreamProvider.autoDispose.family<List<StatusPollVote>, String>(
  (ref, id) => ref.watch(statusRepositoryProvider).watchPollVotes(id),
);
final _answersProvider = StreamProvider.autoDispose.family<List<StatusAnswer>, String>(
  (ref, id) => ref.watch(statusRepositoryProvider).watchAnswers(id),
);

/// Emoji reactions counted by emoji; a plain like counts as a heart.
Map<String, int> reactionBreakdown(Iterable<StatusReaction> reactions) {
  final out = <String, int>{};
  for (final r in reactions) {
    final e = r.emoji ?? (r.liked ? '❤️' : null);
    if (e != null) out[e] = (out[e] ?? 0) + 1;
  }
  return Map.fromEntries(out.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
}

/// Insights for one of my statuses: views, reach, replies, reactions, link
/// taps, poll votes (who voted what) and answers.
Future<void> showStatusInsightsSheet(BuildContext context, StatusItem item) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => StatusInsightsSheet(item: item),
    );

class StatusInsightsSheet extends ConsumerWidget {
  const StatusInsightsSheet({super.key, required this.item});
  final StatusItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final live = !item.archived;
    final stats = live ? (ref.watch(statusStatsProvider(item.id)).value ?? StatusStats.zero) : (item.stats ?? StatusStats(views: item.viewCount ?? 0));
    final reach = StatusStats.reach(stats.views, item.audienceCount);
    final reactions = live ? ref.watch(_reactionsProvider(item.id)).value ?? const [] : const <StatusReaction>[];
    final breakdown = reactionBreakdown(reactions);
    final polls = item.interactives.where((s) => s.kind == StatusStickerKind.poll).toList();
    final asks = item.interactives.where((s) => s.kind == StatusStickerKind.question).toList();
    final hasLink = item.interactives.any((s) => s.kind == StatusStickerKind.link);
    final votes = live && polls.isNotEmpty ? ref.watch(_pollVotesProvider(item.id)).value ?? const [] : const <StatusPollVote>[];
    final answers = live && asks.isNotEmpty ? ref.watch(_answersProvider(item.id)).value ?? const [] : const <StatusAnswer>[];

    Widget tile(String label, String value, IconData icon) => Container(
          padding: const EdgeInsets.all(Gap.md),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: theme.colorScheme.primary),
            Gap.h8,
            Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            Text(label, style: theme.textTheme.bodySmall),
          ]),
        );

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.8,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.xl),
        children: [
          Text('Insights', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
          Gap.h4,
          Text(
            item.createdAt == null ? '' : 'Posted ${chatListStamp(item.createdAt)}',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          Gap.h16,
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: Gap.sm,
            crossAxisSpacing: Gap.sm,
            childAspectRatio: 1.15,
            children: [
              tile('Views', '${stats.views}', Icons.visibility_outlined),
              tile('Reach', item.audienceCount == 0 ? '-' : '${(reach * 100).round()}%', Icons.podcasts_rounded),
              tile('Replies', '${stats.replies}', Icons.reply_rounded),
              tile('Reactions', '${stats.reactions}', Icons.favorite_border_rounded),
              if (hasLink) tile('Link taps', '${stats.linkTaps}', Icons.link_rounded),
              if (polls.isNotEmpty) tile('Poll votes', '${stats.votes}', Icons.poll_outlined),
              if (asks.isNotEmpty) tile('Answers', '${stats.answers}', Icons.question_answer_outlined),
            ],
          ),
          if (item.audienceCount > 0) ...[
            Gap.h8,
            Text(
              '${stats.views} of ${item.audienceCount} ${item.audienceCount == 1 ? 'person' : 'people'} who could see it viewed it.',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if (breakdown.isNotEmpty) ...[
            Gap.h16,
            Text('Reactions', style: theme.textTheme.titleSmall),
            Gap.h8,
            Wrap(spacing: Gap.sm, runSpacing: Gap.sm, children: [
              for (final e in breakdown.entries)
                Chip(avatar: Text(e.key, style: const TextStyle(fontSize: 16)), label: Text('${e.value}')),
            ]),
          ],
          for (final p in polls) ...[
            Gap.h16,
            Text(p.text, style: theme.textTheme.titleSmall),
            Gap.h8,
            _PollResults(item: item, sticker: p, votes: votes.where((v) => v.stickerId == p.id).toList(), showVoters: live),
          ],
          for (final q in asks) ...[
            Gap.h16,
            Text('Responses: ${q.text}', style: theme.textTheme.titleSmall),
            Gap.h8,
            if (!live)
              Text('Answers are removed when a status expires.', style: theme.textTheme.bodySmall)
            else if (answers.where((a) => a.stickerId == q.id).isEmpty)
              Text('No answers yet.', style: theme.textTheme.bodySmall)
            else
              for (final a in answers.where((a) => a.stickerId == q.id))
                Container(
                  margin: const EdgeInsets.only(bottom: Gap.sm),
                  padding: const EdgeInsets.all(Gap.md),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(Radii.md),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.name ?? 'Someone', style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Gap.h4,
                    Text(a.text),
                  ]),
                ),
          ],
          if (!live) ...[
            Gap.h16,
            Text('Who viewed and reacted is removed when a status expires. The numbers stay.', style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

class _PollResults extends StatelessWidget {
  const _PollResults({required this.item, required this.sticker, required this.votes, required this.showVoters});
  final StatusItem item;
  final StatusSticker sticker;
  final List<StatusPollVote> votes;
  final bool showVoters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tally = item.tallyFor(sticker);
    final pct = tally.percents();
    return Column(children: [
      for (var i = 0; i < sticker.options.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: Gap.md),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(sticker.options[i], style: const TextStyle(fontWeight: FontWeight.w600))),
              Text('${tally.counts[i]} · ${pct[i]}%', style: theme.textTheme.bodySmall),
            ]),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: tally.share(i), minHeight: 8),
            ),
            if (showVoters && votes.any((v) => v.option == i))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  votes.where((v) => v.option == i).map((v) => v.name ?? 'Someone').join(', '),
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ]),
        ),
    ]);
  }
}
