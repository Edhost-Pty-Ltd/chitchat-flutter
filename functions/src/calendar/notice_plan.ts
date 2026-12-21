// Shared by ChitChat Calendar's reminders and the task lists' reminders.
import { Timestamp } from 'firebase-admin/firestore';
/** Times in messages (most users are in South Africa). */
const TZ = 'Africa/Johannesburg';
/** Minutes before the start when a message goes out (0: time is up). */
export const NOTICE_MINUTES = [60, 30, 15, 10, 5, 2, 0];
export function clock(ms: number): string {
  return new Intl.DateTimeFormat('en-ZA', { timeZone: TZ, weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }).format(new Date(ms));
}

export function inLabel(ms: number, now = Date.now()): string {
  const min = Math.max(0, Math.round((ms - now) / 60000));
  if (min < 1) return 'now';
  if (min < 60) return `in ${min} min`;
  const h = Math.floor(min / 60);
  const m = min % 60;
  if (h < 24) return m ? `in ${h} h ${m} min` : `in ${h} h`;
  const d = Math.floor(h / 24);
  return `in ${d} day${d === 1 ? '' : 's'}`;
}

/**
 * Which notice is due now and when the next one is. Several due at once
 * (created late, or the job was down): only the closest is sent, the others
 * count as sent, so nobody gets a burst of old reminders.
 */
export function plan(atMs: number, sent: number[], now: number, minutes: number[] = NOTICE_MINUTES): { send: number | null; sent: number[]; next: Timestamp | null } {
  const due = minutes.filter((m) => !sent.includes(m) && atMs - m * 60000 <= now);
  const send = due.length ? Math.min(...due) : null;
  const nowSent = [...new Set([...sent, ...due])];
  const later = minutes.filter((m) => !nowSent.includes(m) && atMs - m * 60000 > now);
  const next = later.length ? Timestamp.fromMillis(atMs - Math.max(...later) * 60000) : null;
  return { send, sent: nowSent, next };
}

