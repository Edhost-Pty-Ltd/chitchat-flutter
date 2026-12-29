import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../domain/poll_results.dart';
import '../providers/poll_providers.dart';
import 'poll_results_sheet.dart';

/// A poll in the chat: options with live bars, voting, the closing time and
/// a way into the full results. Works for plain, multiple-answer, ranked and
/// anonymous polls, and for polls sent before those existed.
class PollCard extends ConsumerStatefulWidget {
  const PollCard({super.key, required this.message, required this.fg, required this.meta});
  final ChatMessage message;
  final Color fg;
  final Color meta;

  @override
  ConsumerState<PollCard> createState() => _PollCardState();
}

class _PollCardState extends ConsumerState<PollCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(PollCard old) {
    super.didUpdateWidget(old);
    if (old.message.poll?.closesAt != widget.message.poll?.closesAt) _schedule();
  }

  /// Redraws "Ends in 2 h" now and then, and flips to "Closed" on time.
  void _schedule() {
    _tick?.cancel();
    final poll = widget.message.poll;
    if (poll == null || poll.closesAt == null || pollIsClosed(poll)) return;
    _tick = Timer.periodic(const Duration(seconds: 30), (t) {
      if (!mounted) return;
      setState(() {});
      if (pollIsClosed(widget.message.poll!)) t.cancel();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _vote(Poll poll, String optionId, List<String> mine) async {
    final me = ref.read(currentUidProvider);
    if (me == null) return;
    final List<String> next;
    if (poll.ranked || poll.multiple) {
      // Ranked: the order of tapping is the ranking; tapping again removes it.
      next = mine.contains(optionId) ? (List<String>.of(mine)..remove(optionId)) : [...mine, optionId];
    } else {
      next = mine.contains(optionId) ? <String>[] : [optionId];
    }
    try {
      await ref.read(chatRepositoryProvider).vote(widget.message.chatId, widget.message.id, me, next);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _remind() async {
    try {
      final n = await runWithProgress(
        context,
        () => ref.read(chatRepositoryProvider).remindPollVoters(widget.message.chatId, widget.message.id),
      );
      if (!mounted || n == null) return;
      showSnack(context, n == 0 ? 'Everyone has voted' : 'Reminded $n ${n == 1 ? 'person' : 'people'}');
    } catch (_) {
      // runWithProgress already showed the error.
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final poll = m.poll;
    if (poll == null) return const SizedBox.shrink();
    final fg = widget.fg;
    final meta = widget.meta;
    final me = ref.watch(currentUidProvider) ?? '';
    final votes = ref.watch(pollVotesProvider((chatId: m.chatId, messageId: m.id, anonymous: poll.anonymous))).value ?? const {};
    final results = PollResults.of(poll, tally: m.pollTally, votes: votes);
    final mine = votes[me] ?? const <String>[];
    final closed = pollIsClosed(poll);
    final ends = pollEndsLabel(poll);
    final mineSender = m.senderId == me;
    final hint = closed
        ? 'Voting is closed'
        : poll.ranked
            ? 'Tap in order of preference'
            : poll.multiple
                ? 'Select one or more'
                : 'Select one';
    return SizedBox(
      width: 260,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(Ionicons.statsChartOutline, color: fg, size: 18),
              ),
              Gap.w8,
              Expanded(
                child: Text(poll.question, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 15.5)),
              ),
            ],
          ),
          Gap.h4,
          Wrap(
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(hint, style: TextStyle(color: meta, fontSize: 12)),
              if (poll.anonymous) _Tag(icon: Icons.visibility_off_outlined, text: 'Anonymous', color: meta),
              if (poll.ranked) _Tag(icon: Icons.format_list_numbered_rounded, text: 'Ranked', color: meta),
              if (ends != null) _Tag(icon: closed ? Icons.lock_outline : Icons.timer_outlined, text: ends, color: meta),
            ],
          ),
          Gap.h8,
          for (final o in poll.options)
            _OptionRow(
              text: o.text,
              fg: fg,
              meta: meta,
              rank: poll.ranked ? mine.indexOf(o.id) + 1 : 0,
              selected: mine.contains(o.id),
              multiple: poll.multiple,
              ranked: poll.ranked,
              count: results.countOf(o.id),
              share: results.shareOf(o.id),
              percent: results.percentOf(o.id),
              winner: closed && results.isWinner(o.id),
              onTap: closed ? () => showPollResults(context, m) : () => _vote(poll, o.id, mine),
            ),
          Gap.h4,
          Row(
            children: [
              Expanded(
                child: Text(
                  '${results.voters} ${results.voters == 1 ? 'vote' : 'votes'}',
                  style: TextStyle(color: meta, fontSize: 12),
                ),
              ),
              if (mineSender && !closed && !m.pending)
                _LinkButton(label: 'Remind', icon: Ionicons.notificationsOutline, color: fg, onTap: _remind),
              _LinkButton(label: 'Results', icon: Ionicons.barChartOutline, color: fg, onTap: () => showPollResults(context, m)),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.icon, required this.text, required this.color});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 3),
          Text(text, style: TextStyle(color: color, fontSize: 12)),
        ],
      );
}

class _LinkButton extends StatelessWidget {
  const _LinkButton({required this.label, required this.icon, required this.color, required this.onTap});
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 4),
              Text(label, style: TextStyle(color: color, fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.text,
    required this.fg,
    required this.meta,
    required this.rank,
    required this.selected,
    required this.multiple,
    required this.ranked,
    required this.count,
    required this.share,
    required this.percent,
    required this.winner,
    required this.onTap,
  });

  final String text;
  final Color fg;
  final Color meta;

  /// 1-based place in my ranking (0 = not ranked).
  final int rank;
  final bool selected;
  final bool multiple;
  final bool ranked;
  final int count;
  final double share;
  final String percent;
  final bool winner;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Widget marker = ranked
        ? Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? fg : Colors.transparent,
              border: Border.all(color: fg, width: 1.5),
            ),
            child: selected
                ? Text('$rank', style: TextStyle(color: _on(fg), fontSize: 11.5, fontWeight: FontWeight.w800))
                : null,
          )
        : Icon(
            selected
                ? (multiple ? Ionicons.checkbox : Ionicons.checkmarkCircle)
                : (multiple ? Ionicons.squareOutline : Ionicons.ellipseOutline),
            size: 20,
            color: fg,
          );
    return Semantics(
      button: true,
      selected: selected,
      label: '$text, $count ${count == 1 ? 'vote' : 'votes'}, $percent${winner ? ', winner' : ''}',
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  marker,
                  Gap.w8,
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(color: fg, fontWeight: winner ? FontWeight.w800 : FontWeight.w400),
                    ),
                  ),
                  if (winner) ...[Icon(Ionicons.trophy, size: 14, color: fg), const SizedBox(width: 4)],
                  Text('$count', style: TextStyle(color: meta, fontWeight: FontWeight.w600)),
                  const SizedBox(width: 6),
                  SizedBox(width: 34, child: Text(percent, textAlign: TextAlign.end, style: TextStyle(color: meta, fontSize: 12))),
                ],
              ),
              Gap.h4,
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: winner ? 6 : 5,
                  color: fg,
                  backgroundColor: fg.withValues(alpha: 0.15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A readable colour on top of [c].
  static Color _on(Color c) => c.computeLuminance() > 0.5 ? Colors.black : Colors.white;
}
