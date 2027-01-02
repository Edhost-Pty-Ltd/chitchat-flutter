import { describe, expect, it } from 'vitest';
import { localMinutesOf, nextOccurrence, occurrenceFrom, repeatLabel, type RepeatRule } from '../../src/meetings/repeat';
// South Africa, UTC+2. 2026-06-02 is a Tuesday.
const SA = 120;
const sa = (iso: string) => Date.parse(`${iso}+02:00`);
const rule = (days: number[], until: number | null = null): RepeatRule => ({ days, localMinutes: 8 * 60 + 30, offsetMinutes: SA, until });
describe('repeating meetings', () => {
  it('keeps the local time of day', () => {
    expect(localMinutesOf(sa('2026-06-02T08:30:00'), SA)).toBe(510);
    expect(localMinutesOf(sa('2026-06-02T00:15:00'), SA)).toBe(15);
  });
  it('every Tuesday: moves a Monday start to Tuesday, then weekly', () => {
    const first = occurrenceFrom(rule([2]), sa('2026-06-01T08:30:00'));
    expect(first).toBe(sa('2026-06-02T08:30:00'));
    expect(nextOccurrence(rule([2]), first!)).toBe(sa('2026-06-09T08:30:00'));
  });
  it('every day and weekdays', () => {
    expect(nextOccurrence(rule([1, 2, 3, 4, 5, 6, 7]), sa('2026-06-02T08:30:00'))).toBe(sa('2026-06-03T08:30:00'));
    // Friday → Monday.
    expect(nextOccurrence(rule([1, 2, 3, 4, 5]), sa('2026-06-05T08:30:00'))).toBe(sa('2026-06-08T08:30:00'));
  });
  it('same day later or earlier than the start time', () => {
    expect(occurrenceFrom(rule([2]), sa('2026-06-02T08:00:00'))).toBe(sa('2026-06-02T08:30:00'));
    expect(occurrenceFrom(rule([2]), sa('2026-06-02T09:00:00'))).toBe(sa('2026-06-09T08:30:00'));
  });
  it('stops after the end date', () => {
    const r = rule([2], sa('2026-06-10T23:59:00'));
    expect(nextOccurrence(r, sa('2026-06-02T08:30:00'))).toBe(sa('2026-06-09T08:30:00'));
    expect(nextOccurrence(r, sa('2026-06-09T08:30:00'))).toBeNull();
  });
  it('labels', () => {
    expect(repeatLabel([2], 510)).toBe('Every Tuesday at 08:30');
    expect(repeatLabel([7, 1, 2, 3, 4, 5, 6], 510)).toBe('Every day at 08:30');
    expect(repeatLabel([1, 2, 3, 4, 5], 540)).toBe('Every weekday at 09:00');
    expect(repeatLabel([5, 1, 3], 1020)).toBe('Every Mon, Wed and Fri at 17:00');
  });
});
