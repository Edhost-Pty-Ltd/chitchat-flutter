// ─── Polls: tally, reminders and scheduled polls ─────────────────────────────
// Votes are chats/{chatId}/messages/{messageId}/votes/{uid} (the rules let
// each person write only their own, and in anonymous polls read only their
// own). onPollVoteWritten counts them into `pollTally` on the message, which
// every member can read. Scheduled polls wait in chats/{chatId}/scheduled
// until publishScheduledPolls posts them.
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { z } from 'zod';
import { db } from '../config/firebase_admin';
import { APNS_KEY_P8, FIRESTORE_DATABASE_ID, REGION, SCHEDULER_REGION } from '../config/environment';
import { devicesFor, sendFcm, sendIosAlert, type DeviceRow } from '../notifications/notifications.service';
import { log } from '../utils/logger';
import { parse, requireUid } from '../utils/validators';
import { tallyPoll, type PollShape } from './poll_tally';

/** The creator may nudge people who have not voted at most this often. */
export const REMIND_COOLDOWN_MS = 30 * 60 * 1000;

interface PollField extends PollShape {
  question?: string;
  anonymous?: boolean;
  closesAt?: Timestamp | null;
}

/** Recount a poll when a vote is added, changed or taken back. */
export const onPollVoteWritten = onDocumentWritten(
  { database: FIRESTORE_DATABASE_ID, document: 'chats/{chatId}/messages/{messageId}/votes/{voterUid}', region: REGION, retry: false },
  async (event) => {
    const { chatId, messageId } = event.params;
    const msgRef = db.doc(`chats/${chatId}/messages/${messageId}`);
    // In a transaction, so two votes at once cannot leave a stale count.
    await db.runTransaction(async (tx) => {
      const [msg, votes] = await Promise.all([tx.get(msgRef), tx.get(msgRef.collection('votes'))]);
      const poll = msg.get('poll') as PollField | undefined;
      if (!msg.exists || !poll || !Array.isArray(poll.options)) return;
      const byVoter: Record<string, unknown> = {};
      votes.forEach((v) => {
        byVoter[v.id] = v.get('optionIds');
      });
      tx.update(msgRef, { pollTally: { ...tallyPoll(poll, byVoter), updatedAt: Timestamp.now() } });
    });
  },
);

/** Push a short text to members (no chat-list change). Muted chats are skipped. */
async function nudge(chatId: string, messageId: string, uids: string[], title: string, body: string): Promise<number> {
  if (uids.length === 0) return 0;
  const inbox = await db.getAll(...uids.map((u) => db.doc(`users/${u}/inbox/${chatId}`)));
  const now = Date.now();
  const audible = uids.filter((_, i) => {
    const until = inbox[i].get('mutedUntil') as Timestamp | null | undefined;
    return !until || until.toMillis() < now;
  });
  const devices = await devicesFor(audible);
  const data = {
    type: 'message', chatId, messageId, senderId: '', isGroup: 'true', title, body, senderName: title, senderPhone: '', senderPhotoPath: '',
  };
  const viaApns = devices.filter((d) => d.platform === 'ios' && d.apnsToken);
  const apnsBy = new Map<string, DeviceRow[]>();
  for (const d of viaApns) apnsBy.set(d.uid, [...(apnsBy.get(d.uid) ?? []), d]);
  const [fcm, ...apns] = await Promise.all([
    sendFcm(devices.filter((d) => !viaApns.includes(d)), (d) => d.platform === 'android'
      ? { data, android: { priority: 'high' as const, ttl: 6 * 3600 * 1000 } }
      : {
          notification: { title, body },
          data,
          apns: { payload: { aps: { sound: 'default', threadId: chatId } }, headers: { 'apns-push-type': 'alert', 'apns-priority': '10' } },
        }),
    ...[...apnsBy.values()].map((ds) => sendIosAlert(ds, { title, body, data, threadId: chatId })),
  ]);
  return fcm + apns.reduce((a, b) => a + b, 0);
}

/** Members who are not the creator and have not voted yet. */
async function nonVoters(chatId: string, messageId: string, creator: string): Promise<string[]> {
  const chat = await db.doc(`chats/${chatId}`).get();
  const members: string[] = chat.get('members') ?? [];
  const voted = new Set((await db.collection(`chats/${chatId}/messages/${messageId}/votes`).select().get()).docs.map((d) => d.id));
  return members.filter((m) => m !== creator && !voted.has(m));
}

const remindSchema = z.object({
  chatId: z.string().regex(/^[A-Za-z0-9_\-]{1,200}$/),
  messageId: z.string().regex(/^[A-Za-z0-9_\-]{1,200}$/),
});

/** The poll's creator nudges the people who have not voted (once every 30 minutes). */
export const remindPollVoters = onCall({ region: REGION, secrets: [APNS_KEY_P8] }, async (request) => {
  const uid = await requireUid(request);
  const { chatId, messageId } = parse(remindSchema, request.data);
  const ref = db.doc(`chats/${chatId}/messages/${messageId}`);
  const [msg, chat] = await Promise.all([ref.get(), db.doc(`chats/${chatId}`).get()]);
  const poll = msg.get('poll') as PollField | undefined;
  if (!msg.exists || !poll || msg.get('deletedForEveryone') === true) throw new HttpsError('not-found', 'Poll not found');
  if (msg.get('senderId') !== uid || !((chat.get('members') as string[] | undefined) ?? []).includes(uid)) {
    throw new HttpsError('permission-denied', 'Only the person who sent the poll can remind people');
  }
  if (poll.closesAt && poll.closesAt.toMillis() <= Date.now()) throw new HttpsError('failed-precondition', 'This poll is closed');
  const last = (msg.get('pollRemindedAt') as Timestamp | undefined)?.toMillis() ?? 0;
  if (Date.now() - last < REMIND_COOLDOWN_MS) {
    throw new HttpsError('resource-exhausted', 'You reminded people a moment ago. Try again later.');
  }
  const who = await nonVoters(chatId, messageId, uid);
  await ref.update({ pollRemindedAt: Timestamp.now() });
  const sent = await nudge(chatId, messageId, who, chat.get('groupName') ?? 'Poll', `Vote in the poll: ${String(poll.question ?? '').slice(0, 120)}`);
  return { reminded: who.length, sent };
});

/** Polls closing within the hour whose automatic reminder is due. Exported for tests. */
export async function sendDueAutoReminders(now: Timestamp = Timestamp.now()): Promise<number> {
  const due = await db.collectionGroup('messages').where('pollRemindAt', '<=', now).limit(200).get();
  let reminded = 0;
  for (const doc of due.docs) {
    const poll = doc.get('poll') as PollField | undefined;
    const chatId = doc.ref.parent.parent!.id;
    const open = !!poll?.closesAt && poll.closesAt.toMillis() > now.toMillis() && doc.get('deletedForEveryone') !== true;
    try {
      if (open && poll) {
        const who = await nonVoters(chatId, doc.id, doc.get('senderId'));
        await nudge(chatId, doc.id, who, 'Poll closing soon', `Closes within the hour: ${String(poll.question ?? '').slice(0, 120)}`);
        reminded += who.length;
      }
    } catch (err) {
      log.warn('poll reminder failed', { chatId, err: String(err) });
    }
    await doc.ref.update({ pollRemindAt: FieldValue.delete() });
  }
  return reminded;
}

/** Every 10 minutes: remind the people who have not voted in polls about to close. */
export const pollAutoReminders = onSchedule(
  { schedule: '*/10 * * * *', region: SCHEDULER_REGION, timeoutSeconds: 300, secrets: [APNS_KEY_P8] },
  async () => {
    const n = await sendDueAutoReminders();
    if (n > 0) log.info('poll auto reminders', { n });
  },
);

/**
 * Post the scheduled polls that are due (chats/{chatId}/scheduled/{id}, written
 * by the sender through the rules). The message takes the scheduled doc's id,
 * so a retry cannot post it twice. Someone who left the chat meanwhile, or a
 * group that now only lets admins send, gets nothing posted. Exported for tests.
 */
export async function publishDueScheduledPolls(now: Timestamp = Timestamp.now()): Promise<{ posted: number; dropped: number }> {
  const due = await db.collectionGroup('scheduled').where('sendAt', '<=', now).limit(200).get();
  let posted = 0;
  let dropped = 0;
  for (const doc of due.docs) {
    const chatRef = doc.ref.parent.parent!;
    const result = await db.runTransaction(async (tx) => {
      const [fresh, chat] = await Promise.all([tx.get(doc.ref), tx.get(chatRef)]);
      if (!fresh.exists) return 'gone';
      const sender = fresh.get('senderId') as string;
      const poll = fresh.get('poll') as PollField | undefined;
      const members: string[] = chat.get('members') ?? [];
      const adminsOnly = chat.get('type') === 'group' && chat.get('settings.onlyAdminsCanSend') === true;
      const mayPost = chat.exists && members.includes(sender) && (!adminsOnly || ((chat.get('admins') as string[]) ?? []).includes(sender));
      const stale = !!poll?.closesAt && poll.closesAt.toMillis() <= now.toMillis();
      if (!poll || !mayPost || stale) {
        tx.delete(doc.ref);
        return 'dropped';
      }
      tx.create(chatRef.collection('messages').doc(doc.id), {
        senderId: sender,
        type: 'poll',
        text: poll.question ?? '',
        poll,
        createdAt: FieldValue.serverTimestamp(),
        deliveredTo: {},
        readBy: {},
        reactions: {},
      });
      tx.delete(doc.ref);
      return 'posted';
    }).catch((err) => {
      log.warn('scheduled poll failed', { path: doc.ref.path, err: String(err) });
      return 'failed';
    });
    if (result === 'posted') posted++;
    if (result === 'dropped') dropped++;
  }
  return { posted, dropped };
}

/** Every minute: post scheduled polls that are due. */
export const publishScheduledPolls = onSchedule(
  { schedule: '* * * * *', region: SCHEDULER_REGION, timeoutSeconds: 120 },
  async () => {
    const r = await publishDueScheduledPolls();
    if (r.posted || r.dropped) log.info('scheduled polls', r);
  },
);
