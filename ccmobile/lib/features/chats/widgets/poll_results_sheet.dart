import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../domain/poll_results.dart';
import '../providers/poll_providers.dart';

/// Full results of a poll: bars and percentages, the winner, who voted for
/// what (open polls), and for ranked polls how the count went.
Future<void> showPollResults(BuildContext context, ChatMessage message) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => PollResultsView(message: message),
    );

class PollResultsView extends ConsumerWidget {
  const PollResultsView({super.key, required this.message});
  final ChatMessage message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The message as it is now (the tally changes as people vote).
    final live = ref.watch(pollMessageProvider((chatId: message.chatId, messageId: message.id))).value ?? message;
    final poll = live.poll ?? message.poll;
    if (poll == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final me = ref.watch(currentUidProvider) ?? '';
    final votes = ref.watch(pollVotesProvider((chatId: live.chatId, messageId: live.id, anonymous: poll.anonymous))).value ?? const {};
    final results = PollResults.of(poll, tally: live.pollTally, votes: votes);
    final closed = pollIsClosed(poll);
    final ends = pollEndsLabel(poll);
    final names = {for (final o in poll.options) o.id: o.text};
    final height = MediaQuery.sizeOf(context).height * 0.86;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xl),
        children: [
          Text(poll.question, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          Gap.h8,
          Wrap(
            spacing: Gap.sm,
            runSpacing: Gap.xs,
            children: [
              _Chip(icon: closed ? Icons.lock_outline : Icons.how_to_vote_outlined, text: closed ? 'Closed' : 'Open'),
              if (ends != null && !closed) _Chip(icon: Icons.timer_outlined, text: ends),
              if (poll.anonymous) const _Chip(icon: Icons.visibility_off_outlined, text: 'Anonymous'),
              if (poll.ranked) const _Chip(icon: Icons.format_list_numbered_rounded, text: 'Ranked choice'),
              if (poll.multiple) const _Chip(icon: Icons.checklist_rounded, text: 'Multiple answers'),
              _Chip(icon: Icons.people_outline, text: '${results.voters} ${results.voters == 1 ? 'vote' : 'votes'}'),
            ],
          ),
          Gap.h16,
          if (results.winners.isNotEmpty)
            _WinnerBanner(
              closed: closed,
              text: results.winners.map((id) => names[id] ?? '').where((t) => t.isNotEmpty).join(' and '),
              tie: results.winners.length > 1,
            ),
          if (results.winners.isNotEmpty) Gap.h16,
          for (final o in poll.options)
            _ResultBar(
              text: o.text,
              count: results.countOf(o.id),
              share: results.shareOf(o.id),
              percent: results.percentOf(o.id),
              winner: results.isWinner(o.id),
              mine: (votes[me] ?? const []).contains(o.id),
              points: results.borda?[o.id],
              ranked: poll.ranked,
            ),
          if (poll.ranked && results.rounds.isNotEmpty) ...[
            Gap.h16,
            _RankedExplainer(results: results, names: names),
          ],
          Gap.h16,
          if (poll.anonymous)
            _Note(
              icon: Icons.visibility_off_outlined,
              text: 'Voting is anonymous. Nobody can see who voted for what.',
            )
          else
            _Voters(poll: poll, votes: votes, ranked: poll.ranked),
          if (live.senderId == me && !closed && !live.pending) ...[
            Gap.h16,
            OutlinedButton.icon(
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Remind people who have not voted'),
              onPressed: () async {
                final n = await runWithProgress(
                  context,
                  () => ref.read(chatRepositoryProvider).remindPollVoters(live.chatId, live.id),
                );
                if (context.mounted && n != null) {
                  showSnack(context, n == 0 ? 'Everyone has voted' : 'Reminded $n ${n == 1 ? 'person' : 'people'}');
                }
              },
            ),
          ],
          Gap.h8,
          Text(
            closed ? 'Voting closed.' : 'Results update as people vote.',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(Radii.full)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _WinnerBanner extends StatelessWidget {
  const _WinnerBanner({required this.closed, required this.text, required this.tie});
  final bool closed;
  final String text;
  final bool tie;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = closed ? (tie ? 'It is a tie' : 'Winner') : (tie ? 'Tied for the lead' : 'Leading');
    return Container(
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [scheme.primary.withValues(alpha: 0.18), scheme.primary.withValues(alpha: 0.06)]),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.emoji_events_rounded, color: scheme.primary, size: 30),
          Gap.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w700, fontSize: 12.5)),
                Text(text, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResultBar extends StatelessWidget {
  const _ResultBar({
    required this.text,
    required this.count,
    required this.share,
    required this.percent,
    required this.winner,
    required this.mine,
    required this.ranked,
    this.points,
  });
  final String text;
  final int count;
  final double share;
  final String percent;
  final bool winner;
  final bool mine;
  final bool ranked;
  final int? points;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colour = winner ? scheme.primary : scheme.primary.withValues(alpha: 0.45);
    return Semantics(
      label: '$text, $count ${count == 1 ? 'vote' : 'votes'}, $percent${winner ? ', winner' : ''}',
      child: Padding(
        padding: const EdgeInsets.only(bottom: Gap.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (winner) ...[Icon(Icons.emoji_events_rounded, size: 16, color: scheme.primary), const SizedBox(width: 4)],
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(fontSize: 15.5, fontWeight: winner ? FontWeight.w800 : FontWeight.w500),
                  ),
                ),
                if (mine) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.check_circle, size: 16, color: scheme.primary)),
                Text(percent, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            Gap.h4,
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: share,
                minHeight: 10,
                color: colour,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            Gap.h4,
            Text(
              ranked
                  ? '$count first-choice ${count == 1 ? 'vote' : 'votes'}${points == null ? '' : ' · $points Borda points'}'
                  : '$count ${count == 1 ? 'vote' : 'votes'}',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// How an instant-runoff count went, round by round.
class _RankedExplainer extends StatelessWidget {
  const _RankedExplainer({required this.results, required this.names});
  final PollResults results;
  final Map<String, String> names;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(Radii.md)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How it was counted', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          Gap.h4,
          Text(
            'Each vote counts for its highest-ranked option still in the race. The option with the fewest votes drops out and its votes move on, until one has more than half.',
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
          ),
          Gap.h8,
          for (var i = 0; i < results.rounds.length; i++) ...[
            Text('Round ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            Text(
              [
                for (final e in results.rounds[i].counts.entries) '${names[e.key] ?? e.key} ${e.value}',
              ].join('  ·  '),
              style: const TextStyle(fontSize: 13),
            ),
            if (results.rounds[i].eliminated.isNotEmpty)
              Text(
                'Dropped: ${results.rounds[i].eliminated.map((id) => names[id] ?? id).join(', ')}',
                style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
            Gap.h8,
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(Radii.md)),
      child: Row(
        children: [
          Icon(icon, size: 20, color: scheme.onSurfaceVariant),
          Gap.w12,
          Expanded(child: Text(text, style: TextStyle(color: scheme.onSurfaceVariant))),
        ],
      ),
    );
  }
}

/// Who voted for each option (open polls only).
class _Voters extends ConsumerWidget {
  const _Voters({required this.poll, required this.votes, required this.ranked});
  final Poll poll;
  final Map<String, List<String>> votes;
  final bool ranked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    if (votes.isEmpty) return const _Note(icon: Icons.how_to_vote_outlined, text: 'No votes yet.');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Who voted', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        Gap.h8,
        for (final o in poll.options)
          Builder(builder: (context) {
            // Ranked polls list everyone who ranked it, with the place they gave it.
            final people = [
              for (final e in votes.entries)
                if (e.value.contains(o.id)) (uid: e.key, place: e.value.indexOf(o.id) + 1),
            ]..sort((a, b) => a.place.compareTo(b.place));
            if (people.isEmpty) return const SizedBox.shrink();
            return ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Text(o.text, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${people.length} ${people.length == 1 ? 'person' : 'people'}'),
              children: [
                for (final p in people) _VoterTile(uid: p.uid, place: ranked ? p.place : null),
              ],
            );
          }),
      ],
    );
  }
}

class _VoterTile extends ConsumerWidget {
  const _VoterTile({required this.uid, this.place});
  final String uid;
  final int? place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider(uid));
    final photo = ref.watch(userProfileProvider(uid)).value?.photoPath;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Avatar(name: name, photoPath: photo, size: 34),
      title: Text(name),
      trailing: place == null
          ? null
          : Text(
              place == 1 ? '1st choice' : '#$place',
              style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5),
            ),
    );
  }
}
