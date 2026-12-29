import { describe, expect, it } from 'vitest';
import { Timestamp } from 'firebase-admin/firestore';
import { cleanBallot, runInstantRunoff, tallyPoll } from '../../src/messages/poll_tally';
import { disappearLabel, isDisappearChoice, newMessageStamps } from '../../src/messages/disappearing';

const opts = (n: number) => Array.from({ length: n }, (_, i) => ({ id: `o${i}` }));

describe('poll tally', () => {
  it('counts a single-choice poll and keeps only each voter\'s first pick', () => {
    const t = tallyPoll({ options: opts(3) }, { a: ['o0'], b: ['o0', 'o1'], c: ['o2'], d: [] });
    expect(t.voters).toBe(3);
    expect(t.counts).toEqual({ o0: 2, o1: 0, o2: 1 });
    expect(t.winners).toEqual(['o0']);
  });
  it('counts several ticks per voter when multiple, ignoring unknown ids and repeats', () => {
    const t = tallyPoll({ options: opts(3), multiple: true }, { a: ['o0', 'o1', 'o1', 'zz'], b: ['o1'] });
    expect(t.counts).toEqual({ o0: 1, o1: 2, o2: 0 });
  });
  it('has no winner without votes', () => {
    expect(tallyPoll({ options: opts(2) }, {}).winners).toEqual([]);
  });
  it('cleanBallot rejects non-lists', () => {
    expect(cleanBallot({ options: opts(2) }, 'o0')).toEqual([]);
  });
  it('ranked: instant runoff moves votes from the dropped option', () => {
    // First choices: o0 x2, o1 x2, o2 x1. o2 drops; its voter prefers o1, so o1 wins 3-2.
    const votes = { a: ['o0', 'o1'], b: ['o0', 'o2'], c: ['o1', 'o0'], d: ['o1', 'o2'], e: ['o2', 'o1', 'o0'] };
    const t = tallyPoll({ options: opts(3), ranked: true }, votes);
    expect(t.counts).toEqual({ o0: 2, o1: 2, o2: 1 });
    expect(t.rounds).toHaveLength(2);
    expect(t.rounds![0].eliminated).toEqual(['o2']);
    expect(t.winners).toEqual(['o1']);
    // Borda: first = 2 points, second = 1.
    expect(t.borda).toEqual({ o0: 5, o1: 6, o2: 4 });
  });
  it('ranked: a first-round majority wins at once', () => {
    const t = tallyPoll({ options: opts(3), ranked: true }, { a: ['o1'], b: ['o1', 'o0'], c: ['o2'] });
    expect(t.rounds).toHaveLength(1);
    expect(t.winners).toEqual(['o1']);
  });
  it('ranked: a full tie is reported as a tie', () => {
    expect(runInstantRunoff(['o0', 'o1'], [['o0'], ['o1']]).winners.sort()).toEqual(['o0', 'o1']);
  });
  it('ranked: exhausted ballots stop counting', () => {
    // o2 is dropped, its ballot has no other choice, so o0 has 1 of 2 live ballots... then 2 of 3 round-1 voters.
    const r = runInstantRunoff(['o0', 'o1', 'o2'], [['o0'], ['o0'], ['o1'], ['o1'], ['o2']]);
    expect(r.rounds[0].eliminated).toEqual(['o2']);
    expect(r.winners.sort()).toEqual(['o0', 'o1']);
  });
});

describe('disappearing message stamps', () => {
  const at = Timestamp.fromMillis(1_700_000_000_000);
  it('accepts only the offered timers', () => {
    expect([0, 3600, 21600, 86400].every(isDisappearChoice)).toBe(true);
    expect(isDisappearChoice(5)).toBe(false);
    expect(isDisappearChoice('3600')).toBe(false);
    expect(disappearLabel(3600)).toBe('1 hour');
    expect(disappearLabel(86400)).toBe('24 hours');
  });
  it('sets expiresAt = createdAt + timer, never for system messages or when off', () => {
    expect(newMessageStamps({ type: 'text', senderId: 'u' }, 3600, at).expiresAt?.toMillis()).toBe(at.toMillis() + 3_600_000);
    expect(newMessageStamps({ type: 'text', senderId: 'u' }, 0, at)).toEqual({});
    expect(newMessageStamps({ type: 'system', senderId: 'system' }, 3600, at)).toEqual({});
    expect(newMessageStamps({ type: 'text', senderId: 'u' }, undefined, at)).toEqual({});
  });
  it('schedules the poll reminder an hour before closing, only if that is still ahead', () => {
    const far = Timestamp.fromMillis(at.toMillis() + 5 * 3_600_000);
    const soon = Timestamp.fromMillis(at.toMillis() + 30 * 60_000);
    expect(newMessageStamps({ type: 'poll', senderId: 'u', poll: { closesAt: far } }, 0, at).pollRemindAt?.toMillis()).toBe(far.toMillis() - 3_600_000);
    expect(newMessageStamps({ type: 'poll', senderId: 'u', poll: { closesAt: soon } }, 0, at).pollRemindAt).toBeUndefined();
  });
});
