import 'chat_models.dart';

/// One round of an instant-runoff count (ranked polls).
class PollRound {
  const PollRound({required this.counts, required this.eliminated});
  final Map<String, int> counts;
  final List<String> eliminated;
}

/// What a poll shows: counts, who leads, and for ranked polls the rounds.
///
/// The counts come from `pollTally` on the message (functions
/// onPollVoteWritten), which exists for anonymous polls too. A poll without a
/// tally yet (sent before this existed, or the server has not counted the
/// first vote) is counted here from the votes the phone can read.
///
/// Ranked polls are decided by instant runoff: each ballot counts for its
/// highest-ranked option still in the race, and the option with the fewest is
/// dropped until one has more than half. Borda points (n-1 for a first choice,
/// down to 0) are shown next to it.
class PollResults {
  const PollResults({
    required this.voters,
    required this.counts,
    required this.winners,
    this.borda,
    this.rounds = const [],
  });

  final int voters;

  /// Votes per option id (ranked polls: first choices).
  final Map<String, int> counts;

  /// Leading option ids: more than one means a tie. Empty with no votes.
  final List<String> winners;
  final Map<String, int>? borda;
  final List<PollRound> rounds;

  static const empty = PollResults(voters: 0, counts: {}, winners: []);

  factory PollResults.of(Poll poll, {Map<String, dynamic>? tally, Map<String, List<String>> votes = const {}}) {
    if (tally != null && tally['counts'] is Map) return PollResults._fromTally(poll, tally);
    final counts = {for (final o in poll.options) o.id: 0};
    var voters = 0;
    for (final ids in votes.values) {
      final known = ids.where(counts.containsKey).toList();
      if (known.isEmpty) continue;
      voters++;
      // Ranked: only the first choice is known without the server count.
      for (final id in poll.ranked ? known.take(1) : known) {
        counts[id] = counts[id]! + 1;
      }
    }
    final top = counts.values.fold<int>(0, (a, b) => a > b ? a : b);
    return PollResults(
      voters: voters,
      counts: counts,
      winners: top == 0 ? const [] : [for (final e in counts.entries) if (e.value == top) e.key],
    );
  }

  factory PollResults._fromTally(Poll poll, Map<String, dynamic> t) {
    Map<String, int> ints(Object? v) => {
          for (final e in (v is Map ? v : const {}).entries)
            if (e.value is num) e.key as String: (e.value as num).toInt(),
        };
    final counts = {for (final o in poll.options) o.id: 0, ...ints(t['counts'])};
    return PollResults(
      voters: (t['voters'] as num?)?.toInt() ?? 0,
      counts: counts,
      winners: [for (final w in (t['winners'] as List?) ?? const []) if (w is String) w],
      borda: t['borda'] is Map ? ints(t['borda']) : null,
      rounds: [
        for (final r in (t['rounds'] as List?) ?? const [])
          if (r is Map)
            PollRound(
              counts: ints(r['counts']),
              eliminated: [for (final e in (r['eliminated'] as List?) ?? const []) if (e is String) e],
            ),
      ],
    );
  }

  int countOf(String optionId) => counts[optionId] ?? 0;

  /// Share of the people who voted that picked this option (0..1).
  double shareOf(String optionId) => voters == 0 ? 0 : (countOf(optionId) / voters).clamp(0, 1).toDouble();

  /// "40%".
  String percentOf(String optionId) => '${(shareOf(optionId) * 100).round()}%';

  bool isWinner(String optionId) => winners.contains(optionId);
}

/// A poll waiting to be posted: chats/{chatId}/scheduled/{id}.
class ScheduledPoll {
  const ScheduledPoll({required this.id, required this.poll, required this.sendAt});
  final String id;
  final Poll poll;
  final DateTime sendAt;
}

bool pollIsClosed(Poll poll, [DateTime? now]) {
  final at = poll.closesAt;
  return at != null && !at.isAfter(now ?? DateTime.now());
}

/// "Ends in 2 h", "Ends in 35 min", "Ends in 3 days", "Closed"; null for a poll with no end.
String? pollEndsLabel(Poll poll, [DateTime? now]) {
  final at = poll.closesAt;
  if (at == null) return null;
  final left = at.difference(now ?? DateTime.now());
  if (left.isNegative || left == Duration.zero) return 'Closed';
  if (left.inDays >= 2) return 'Ends in ${left.inDays} days';
  if (left.inHours >= 1) return 'Ends in ${left.inHours} h';
  return 'Ends in ${left.inMinutes.clamp(1, 59)} min';
}
