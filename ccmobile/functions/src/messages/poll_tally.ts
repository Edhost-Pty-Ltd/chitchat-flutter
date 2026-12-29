// ─── Poll results ────────────────────────────────────────────────────────────
// Pure functions: the votes in, the tally out. polls.service.ts writes the
// tally on the message (`pollTally`), so anonymous polls can show results
// without members being able to read each other's votes.

/** The automatic reminder goes out this long before a poll closes. */
export const AUTO_REMIND_BEFORE_MS = 60 * 60 * 1000;

export interface PollShape {
  options: { id: string }[];
  multiple?: boolean;
  ranked?: boolean;
}

export interface IrvRound {
  /** Votes each remaining option had this round (first remaining choice per ballot). */
  counts: Record<string, number>;
  /** Options dropped at the end of the round. */
  eliminated: string[];
}

export interface PollTally {
  /** People who voted. */
  voters: number;
  /** Plain polls: votes per option. Ranked polls: first-choice votes per option. */
  counts: Record<string, number>;
  /** Ranked polls only: Borda points (n-1 for a first choice, down to 0). */
  borda?: Record<string, number>;
  /** Ranked polls only: instant-runoff rounds. */
  rounds?: IrvRound[];
  /** Leading option(s): the instant-runoff winner for ranked polls, else the most votes. Empty with no votes. */
  winners: string[];
}

/** One ballot: known option ids only, no repeats, order kept. Plain polls: only the first when single choice. */
export function cleanBallot(poll: PollShape, optionIds: unknown): string[] {
  if (!Array.isArray(optionIds)) return [];
  const known = new Set(poll.options.map((o) => o.id));
  const seen = new Set<string>();
  const out: string[] = [];
  for (const id of optionIds) {
    if (typeof id !== 'string' || !known.has(id) || seen.has(id)) continue;
    seen.add(id);
    out.push(id);
  }
  return poll.multiple || poll.ranked ? out : out.slice(0, 1);
}

/**
 * Ranked polls are counted by instant runoff: each ballot counts for its
 * highest-ranked option still in the race; if nobody has more than half of the
 * live ballots, the option(s) with the fewest are dropped and the ballots move
 * on. A ballot with nothing left in the race stops counting. When every option
 * left is level, they tie. Borda points are kept alongside as a second view.
 */
export function runInstantRunoff(optionIds: string[], ballots: string[][]): { rounds: IrvRound[]; winners: string[] } {
  const active = new Set(optionIds);
  const rounds: IrvRound[] = [];
  while (active.size > 0) {
    const counts: Record<string, number> = Object.fromEntries([...active].map((id) => [id, 0]));
    let live = 0;
    for (const b of ballots) {
      const pick = b.find((id) => active.has(id));
      if (pick) {
        counts[pick]++;
        live++;
      }
    }
    if (live === 0) {
      rounds.push({ counts, eliminated: [] });
      return { rounds, winners: [] };
    }
    const top = Math.max(...Object.values(counts));
    if (top * 2 > live || active.size === 1) {
      rounds.push({ counts, eliminated: [] });
      return { rounds, winners: [...active].filter((id) => counts[id] === top) };
    }
    const low = Math.min(...Object.values(counts));
    const lowest = [...active].filter((id) => counts[id] === low);
    if (lowest.length === active.size) {
      rounds.push({ counts, eliminated: [] });
      return { rounds, winners: lowest };
    }
    rounds.push({ counts, eliminated: lowest });
    lowest.forEach((id) => active.delete(id));
  }
  return { rounds, winners: [] };
}

/** `votes`: voter uid -> the option ids they chose (ranked polls: best first). */
export function tallyPoll(poll: PollShape, votes: Record<string, unknown>): PollTally {
  const ids = poll.options.map((o) => o.id);
  const ballots = Object.values(votes).map((v) => cleanBallot(poll, v)).filter((b) => b.length > 0);
  const counts: Record<string, number> = Object.fromEntries(ids.map((id) => [id, 0]));
  if (!poll.ranked) {
    for (const b of ballots) for (const id of b) counts[id]++;
    const top = Math.max(0, ...Object.values(counts));
    return { voters: ballots.length, counts, winners: top > 0 ? ids.filter((id) => counts[id] === top) : [] };
  }
  const borda: Record<string, number> = Object.fromEntries(ids.map((id) => [id, 0]));
  for (const b of ballots) {
    counts[b[0]]++;
    b.forEach((id, i) => {
      borda[id] += Math.max(0, ids.length - 1 - i);
    });
  }
  const { rounds, winners } = runInstantRunoff(ids, ballots);
  return { voters: ballots.length, counts, borda, rounds, winners };
}
