// ─── Repeating meetings: when the next one is ────────────────────────────────
// Pure functions (no Firestore), shared by createMeeting and the job that
// schedules each next meeting of a series (meetings.service.ts).
//
// Times are kept as the organiser's wall clock: the minute of the day and
// their UTC offset when they set it up (South Africa has no daylight saving,
// so the offset does not move). Days are ISO weekdays: 1 = Monday … 7 = Sunday.

export interface RepeatRule {
  days: number[];
  /** Minutes after local midnight (8:30 → 510). */
  localMinutes: number;
  /** Organiser's UTC offset in minutes (South Africa: 120). */
  offsetMinutes: number;
  /** No meeting starts after this (ms), or null: repeats until stopped. */
  until: number | null;
}

const DAY_MS = 86_400_000;
const NAMES = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/** ISO weekday of a local wall-clock instant expressed as UTC ms. */
function isoWeekday(localMs: number): number {
  const d = new Date(localMs).getUTCDay();
  return d === 0 ? 7 : d;
}

/** The wall-clock minute of the day of [ms] for someone at [offsetMinutes]. */
export function localMinutesOf(ms: number, offsetMinutes: number): number {
  const local = ms + offsetMinutes * 60_000;
  return Math.floor((((local % DAY_MS) + DAY_MS) % DAY_MS) / 60_000);
}

/** The first start at or after [fromMs] on one of the days, or null (past until). */
export function occurrenceFrom(rule: RepeatRule, fromMs: number): number | null {
  const off = rule.offsetMinutes * 60_000;
  const dayStart = Math.floor((fromMs + off) / DAY_MS) * DAY_MS;
  for (let i = 0; i <= 7; i++) {
    const localStart = dayStart + i * DAY_MS + rule.localMinutes * 60_000;
    const start = localStart - off;
    if (start < fromMs || !rule.days.includes(isoWeekday(localStart))) continue;
    return rule.until !== null && start > rule.until ? null : start;
  }
  return null;
}

/** The start after the one at [startMs]. */
export function nextOccurrence(rule: RepeatRule, startMs: number): number | null {
  return occurrenceFrom(rule, startMs + 60_000);
}

/** "Every Tuesday at 08:30", "Every weekday at 09:00", "Every Mon, Wed and Fri at 17:00". */
export function repeatLabel(days: number[], localMinutes: number): string {
  const set = [...new Set(days)].sort((a, b) => a - b);
  const hh = String(Math.floor(localMinutes / 60)).padStart(2, '0');
  const mm = String(localMinutes % 60).padStart(2, '0');
  const key = set.join('');
  let when: string;
  if (key === '1234567') when = 'Every day';
  else if (key === '12345') when = 'Every weekday';
  else if (key === '67') when = 'Every weekend';
  else if (set.length === 1) when = `Every ${NAMES[set[0] - 1]}`;
  else {
    const short = set.map((d) => NAMES[d - 1].slice(0, 3));
    when = `Every ${short.slice(0, -1).join(', ')} and ${short[short.length - 1]}`;
  }
  return `${when} at ${hh}:${mm}`;
}
