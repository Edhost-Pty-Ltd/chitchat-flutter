// ─── Repeated scam-message detection ─────────────────────────────────────────
// The same text sent by one person to many different chats in a short time is
// how scam and spam campaigns work. We never block: the sender gets
// users/{uid}.flags.massMessaging, and every message of the burst gets
// suspected: true so recipients see a warning.
import { Timestamp, FieldValue } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { log } from '../utils/logger';
import { sha256 } from './security.service';

/** More than this many different chats within the window = mass messaging. */
export const MASS_RECIPIENTS = 20;
export const MASS_WINDOW_MS = 10 * 60 * 1000;
const MIN_TEXT = 15;
const MAX_TRACKED = 120;

/** Lower case, letters and digits only, single spaces: small edits do not hide a copy. */
export function normaliseForHash(text: string): string {
  return text.toLowerCase().normalize('NFKD').replace(/[^\p{L}\p{N}\s]/gu, '').replace(/\s+/g, ' ').trim();
}

export function messageHash(text: string): string | null {
  const n = normaliseForHash(text);
  return n.length < MIN_TEXT ? null : sha256(n).slice(0, 24);
}

export interface BurstState { windowStart: number; chats: string[]; refs: string[]; flagged: boolean }

/** Add one message to the burst window; pure so it can be tested without Firestore. */
export function advanceBurst(state: BurstState | undefined, chatId: string, ref: string, now: number): BurstState {
  const fresh = !state || now - state.windowStart >= MASS_WINDOW_MS;
  const cur: BurstState = fresh ? { windowStart: now, chats: [], refs: [], flagged: false } : { ...state! };
  if (!cur.chats.includes(chatId) && cur.chats.length < MAX_TRACKED) cur.chats = [...cur.chats, chatId];
  if (cur.refs.length < MAX_TRACKED) cur.refs = [...cur.refs, ref];
  if (cur.chats.length > MASS_RECIPIENTS) cur.flagged = true;
  return cur;
}

export async function detectMassMessaging(chatId: string, messageId: string, senderId: string, text: string): Promise<boolean> {
  const hash = messageHash(text);
  if (!hash) return false;
  const trackRef = db.collection('massMessageTrack').doc(`${senderId}_${hash}`);
  const now = Date.now();
  const { next, newlyFlagged } = await db.runTransaction(async (tx) => {
    const snap = await tx.get(trackRef);
    const prev = snap.exists ? (snap.data() as BurstState) : undefined;
    const next = advanceBurst(prev, chatId, `${chatId}/${messageId}`, now);
    tx.set(trackRef, { ...next, expiresAt: Timestamp.fromMillis(now + MASS_WINDOW_MS * 2) });
    return { next, newlyFlagged: next.flagged && !(prev?.flagged && now - prev.windowStart < MASS_WINDOW_MS) };
  });
  if (!next.flagged) return false;
  // The first time: mark every earlier message of the burst. Afterwards only this one.
  const refs = newlyFlagged ? next.refs : [`${chatId}/${messageId}`];
  const writer = db.bulkWriter();
  for (const r of refs) void writer.update(db.doc(`chats/${r.split('/')[0]}/messages/${r.split('/')[1]}`), { suspected: true }).catch(() => undefined);
  await writer.close();
  if (newlyFlagged) {
    await db.collection('users').doc(senderId).set(
      { flags: { massMessaging: true, massMessagingAt: FieldValue.serverTimestamp() } },
      { merge: true },
    );
    log.warn('mass messaging flagged', { senderId, chats: next.chats.length });
  }
  return true;
}
