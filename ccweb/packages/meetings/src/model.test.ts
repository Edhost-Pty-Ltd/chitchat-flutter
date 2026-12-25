import { describe, expect, it } from 'vitest';
import { formatAccessCode, formatDuration, initials, isOpen, normalizeAccessCode, visibleTiles } from './model';

describe('meeting helpers', () => {
  it('formats and normalises access codes the way the server compares them', () => {
    expect(formatAccessCode('abcd2345')).toBe('ABCD-2345');
    expect(normalizeAccessCode(' abcd-2345 ')).toBe('ABCD2345');
  });
  it('only scheduled and active meetings are open', () => {
    expect(isOpen('scheduled')).toBe(true);
    expect(isOpen('active')).toBe(true);
    for (const s of ['ended', 'cancelled', 'expired'] as const) expect(isOpen(s)).toBe(false);
  });
  it('shows "+N more" when tiles overflow', () => {
    expect(visibleTiles([1, 2, 3], 4)).toEqual({ shown: [1, 2, 3], more: 0 });
    expect(visibleTiles([1, 2, 3, 4, 5, 6], 4)).toEqual({ shown: [1, 2, 3], more: 3 });
  });
  it('initials and durations', () => {
    expect(initials('Olivia van der Berg')).toBe('OB');
    expect(initials('gail')).toBe('G');
    expect(formatDuration(65_000)).toBe('01:05');
    expect(formatDuration(3_725_000)).toBe('1:02:05');
  });
});
