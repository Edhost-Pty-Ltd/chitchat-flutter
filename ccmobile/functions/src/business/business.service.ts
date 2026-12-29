// ─── Business automation ─────────────────────────────────────────────────────
// Auto-responder rules copied from react-native/server/src/domain/messaging.ts.
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { z } from 'zod';
import { db } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { parse, requireUid } from '../utils/validators';
import { directChatId, writePeers } from '../chats/chats.service';
import { canStartChat } from '../chats/message_privacy';
import { log } from '../utils/logger';

const DAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
export type WorkSchedule = Record<string, { open: string; close: string }>;

function zonedNow(timeZone: string | null | undefined, now = new Date()): { day: string; minutes: number } {
  if (timeZone) {
    try {
      const parts = new Intl.DateTimeFormat('en-US', {
        timeZone, weekday: 'long', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
      }).formatToParts(now);
      const get = (t: string) => parts.find((p) => p.type === t)?.value ?? '';
      return { day: get('weekday'), minutes: Number(get('hour')) * 60 + Number(get('minute')) };
    } catch {
      /* invalid zone: fall back to UTC */
    }
  }
  return { day: DAYS[now.getUTCDay()], minutes: now.getUTCHours() * 60 + now.getUTCMinutes() };
}

/** "9:00 AM" / "09:00" -> minutes since midnight. */
export function toMinutes(t: string): number | null {
  const ampm = /(\d{1,2}):(\d{2})\s*(AM|PM)/i.exec(t);
  if (ampm) {
    let h = parseInt(ampm[1], 10);
    const m = parseInt(ampm[2], 10);
    if (ampm[3].toUpperCase() === 'PM' && h < 12) h += 12;
    if (ampm[3].toUpperCase() === 'AM' && h === 12) h = 0;
    return h * 60 + m;
  }
  const h24 = /^(\d{1,2}):(\d{2})$/.exec(t.trim());
  return h24 ? parseInt(h24[1], 10) * 60 + parseInt(h24[2], 10) : null;
}

/** No schedule (or every day closed) counts as "outside hours" -> always auto-reply. */
export function isOutsideWorkingHours(schedule: WorkSchedule | null | undefined, timeZone?: string | null, now = new Date()): boolean {
  if (!schedule || Object.keys(schedule).length === 0) return true;
  if (!Object.values(schedule).some((d) => d && d.open !== 'Closed')) return true;
  const { day, minutes } = zonedNow(timeZone, now);
  const today = schedule[day];
  if (!today || today.open === 'Closed') return true;
  const open = toMinutes(today.open);
  const close = toMinutes(today.close);
  if (open === null || close === null) return true;
  return minutes < open || minutes >= close;
}

interface IncomingMessage {
  senderId: string;
  type: string;
  subtype?: string | null;
}

/**
 * Called by the message trigger for direct chats. Sends at most one auto-reply
 * per chat per 24 hours, outside the business's working hours.
 */
export async function maybeAutoRespond(chatId: string, members: string[], message: IncomingMessage): Promise<void> {
  if (message.type === 'system' || message.type === 'call' || message.subtype === 'auto_reply') return;
  if (members.length !== 2) return;
  const businessUid = members.find((m) => m !== message.senderId);
  if (!businessUid) return;
  const business = await db.collection('users').doc(businessUid).get();
  const responder = business.get('business.autoResponder') as { enabled?: boolean; message?: string } | undefined;
  const text = responder?.message?.trim();
  if (business.get('accountType') !== 'business' || !responder?.enabled || !text) return;
  const blocked = await db.doc(`users/${businessUid}/blocked/${message.senderId}`).get();
  if (blocked.exists) return;
  if (!isOutsideWorkingHours(business.get('business.workSchedule'), business.get('business.timezone'))) return;

  const chatRef = db.collection('chats').doc(chatId);
  const shouldSend = await db.runTransaction(async (tx) => {
    const chat = await tx.get(chatRef);
    const last = chat.get(`autoReplyAt.${businessUid}`) as Timestamp | undefined;
    if (last && Date.now() - last.toMillis() < 24 * 3600 * 1000) return false;
    tx.update(chatRef, { [`autoReplyAt.${businessUid}`]: FieldValue.serverTimestamp() });
    return true;
  });
  if (!shouldSend) return;
  await chatRef.collection('messages').add({
    senderId: businessUid,
    type: 'text',
    subtype: 'auto_reply',
    text,
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  });
  log.info('auto-reply sent', { chatId, from: businessUid });
}

// ── Broadcast lists ──────────────────────────────────────────────────────────
// users/{uid}/broadcastLists/{listId} { name, recipients[], lastSentAt, lastMessage }
const broadcastSchema = z.object({
  listId: z.string().min(1).max(128),
  type: z.enum(['text', 'image', 'video', 'file']).default('text'),
  text: z.string().max(8192).optional(),
  media: z
    .object({
      path: z.string().max(400),
      fileName: z.string().max(255).optional(),
      size: z.number().int().nonnegative().optional(),
      mimeType: z.string().max(120).optional(),
    })
    .optional(),
});

/**
 * Send one message to every recipient of a broadcast list, each in their own
 * direct chat (recipients do not see each other). Recipients who blocked the
 * sender are skipped. Business only.
 */
export const sendBroadcast = onCall({ region: REGION, timeoutSeconds: 300 }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(broadcastSchema, request.data);
  if (input.type === 'text' && !input.text?.trim()) throw new HttpsError('invalid-argument', 'Message is empty');
  const me = await db.collection('users').doc(uid).get();
  if (me.get('accountType') !== 'business') throw new HttpsError('permission-denied', 'Broadcasts are a Business feature');
  const listRef = db.doc(`users/${uid}/broadcastLists/${input.listId}`);
  const list = await listRef.get();
  if (!list.exists) throw new HttpsError('not-found', 'Broadcast list not found');
  const recipients: string[] = (list.get('recipients') ?? []).slice(0, 256);

  let sent = 0;
  const skipped: string[] = [];
  for (const target of recipients) {
    const blocked = await db.doc(`users/${target}/blocked/${uid}`).get();
    if (blocked.exists || target === uid) { skipped.push(target); continue; }
    const chatId = directChatId(uid, target);
    const chatRef = db.collection('chats').doc(chatId);
    const exists = (await chatRef.get()).exists;
    // Who can message me: a broadcast never opens a new chat the person refused.
    if (!exists && !(await canStartChat(uid, target)).ok) { skipped.push(target); continue; }
    if (!exists) {
      await chatRef.set({
        type: 'direct', members: [uid, target].sort(), admins: [], createdBy: uid,
        createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), lastMessage: null,
      });
      for (const [a, b] of [[uid, target], [target, uid]]) {
        await db.doc(`users/${a}/inbox/${chatId}`).set({
          chatId, type: 'direct', otherUid: b, title: null, photoPath: null, lastMessage: null, unreadCount: 0,
          pinned: false, archived: false, hidden: false, mutedUntil: null, clearedAt: null, updatedAt: FieldValue.serverTimestamp(),
        });
      }
      await writePeers([uid, target], chatId);
    }
    await chatRef.collection('messages').add({
      senderId: uid,
      type: input.type,
      text: input.text ?? null,
      media: input.media ?? null,
      broadcastListId: input.listId,
      createdAt: FieldValue.serverTimestamp(),
      deliveredTo: {},
      readBy: {},
      reactions: {},
    });
    sent += 1;
  }
  await listRef.update({
    lastSentAt: FieldValue.serverTimestamp(),
    lastMessage: input.text?.slice(0, 200) ?? `[${input.type}]`,
  });
  return { sent, skipped };
});
