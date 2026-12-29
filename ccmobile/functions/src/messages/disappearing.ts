// ─── Disappearing messages (per-chat timer) ──────────────────────────────────
// chats/{chatId}.disappearAfterSec is the timer (absent or 0 = off, and then
// only the 72 h server retention applies). onMessageCreated stamps `expiresAt`
// on each new message, so a phone cannot choose its own; the cleanup job
// deletes by it, and the app hides messages once it has passed.
import { Timestamp } from 'firebase-admin/firestore';
import { bucket, db } from '../config/firebase_admin';
import { log } from '../utils/logger';
import { AUTO_REMIND_BEFORE_MS } from './poll_tally';

/** Timers a chat can be set to, in seconds (0 = off). */
export const DISAPPEAR_CHOICES = [0, 3600, 21600, 86400] as const;

export function isDisappearChoice(sec: unknown): sec is (typeof DISAPPEAR_CHOICES)[number] {
  return typeof sec === 'number' && (DISAPPEAR_CHOICES as readonly number[]).includes(sec);
}

/** "1 hour", "6 hours", "24 hours". */
export function disappearLabel(sec: number): string {
  const h = sec / 3600;
  return h === 1 ? '1 hour' : `${h} hours`;
}

/**
 * Server-owned fields for a new message: when it expires (chat timer) and,
 * for a poll that closes later than an hour from now, when to remind people.
 */
export function newMessageStamps(
  message: { type?: string; senderId?: string; poll?: { closesAt?: Timestamp | null } | null },
  timerSec: unknown,
  createdAt: Timestamp,
): { expiresAt?: Timestamp; pollRemindAt?: Timestamp } {
  const out: { expiresAt?: Timestamp; pollRemindAt?: Timestamp } = {};
  const system = message.senderId === 'system' || message.type === 'system';
  if (!system && isDisappearChoice(timerSec) && timerSec > 0) {
    out.expiresAt = Timestamp.fromMillis(createdAt.toMillis() + timerSec * 1000);
  }
  const closes = message.poll?.closesAt;
  if (message.type === 'poll' && closes && closes.toMillis() - AUTO_REMIND_BEFORE_MS > createdAt.toMillis()) {
    out.pollRemindAt = Timestamp.fromMillis(closes.toMillis() - AUTO_REMIND_BEFORE_MS);
  }
  return out;
}

/**
 * Delete messages whose expiresAt has passed, with their votes and media
 * (also hidden group messages). Returns how many were removed. Exported for tests.
 */
export async function deleteExpiredMessages(now: Timestamp = Timestamp.now(), maxRounds = 20): Promise<number> {
  let total = 0;
  for (const group of ['messages', 'hidden']) {
    for (let round = 0; round < maxRounds; round++) {
      const snap = await db.collectionGroup(group).where('expiresAt', '<=', now).limit(300).get();
      if (snap.empty) break;
      const writer = db.bulkWriter();
      const files: string[] = [];
      const deletes: Promise<void>[] = [];
      for (const doc of snap.docs) {
        for (const p of [doc.get('media.path'), doc.get('media.thumbPath')]) if (typeof p === 'string') files.push(p);
        deletes.push(db.recursiveDelete(doc.ref, writer));
      }
      await Promise.all(deletes);
      await writer.close();
      await Promise.all(files.map((p) => bucket().file(p).delete({ ignoreNotFound: true }).catch(() => undefined)));
      total += snap.size;
    }
  }
  if (total > 0) log.info('disappearing messages deleted', { total });
  return total;
}
