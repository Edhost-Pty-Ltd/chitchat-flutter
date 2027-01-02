// ─── ChitChat Calendar (official account) ────────────────────────────────────
// A system contact every user has a chat with. It posts a message an hour
// before each meeting (meetings/{id}) and each personal reminder
// (users/{uid}/reminders/{id}), and answers what is coming up when written to.
// Its messages are ordinary chat messages: onMessageCreated updates the chat
// list, the unread count and sends the push, as for any friend.
import { onCall } from 'firebase-functions/v2/https';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { FIRESTORE_DATABASE_ID, REGION, SCHEDULER_REGION } from '../config/environment';
import { directChatId, ensureSelfChat } from '../chats/chats.service';
import { requireUid } from '../utils/validators';
import { log } from '../utils/logger';
import { clock, inLabel, plan, NOTICE_MINUTES } from './notice_plan';
export { NOTICE_MINUTES } from './notice_plan';
import { runTaskJobs } from '../tasks/tasks.service';

/** The account's uid (the app shows it with the app logo and a badge). */
export const CALENDAR_UID = 'chitchat_calendar';
const NAME = 'ChitChat Calendar';

async function ensureBotUser(): Promise<void> {
  const ref = db.collection('users').doc(CALENDAR_UID);
  if ((await ref.get()).exists) return;
  await ref.set({
    displayName: NAME,
    displayNameLower: NAME.toLowerCase(),
    about: 'Official ChitChat account · reminders for your calendar',
    photoPath: null,
    accountType: 'official',
    verified: true,
    system: true,
    privacyPublic: { profilePhoto: 'Everyone', about: 'Everyone', lastSeen: 'Nobody', calls: 'Nobody' },
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}

/** The user's chat with the account (created once). True when it is new. */
async function ensureCalendarChat(uid: string): Promise<{ chatId: string; created: boolean }> {
  const chatId = directChatId(uid, CALENDAR_UID);
  const chatRef = db.collection('chats').doc(chatId);
  const created = await db.runTransaction(async (tx) => {
    const snap = await tx.get(chatRef);
    if (snap.exists) return false;
    tx.set(chatRef, {
      type: 'direct',
      members: [uid, CALENDAR_UID].sort(),
      admins: [],
      createdBy: CALENDAR_UID,
      official: true,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      lastMessage: null,
    });
    tx.set(db.doc(`users/${uid}/inbox/${chatId}`), {
      chatId,
      type: 'direct',
      otherUid: CALENDAR_UID,
      title: null,
      photoPath: null,
      lastMessage: null,
      unreadCount: 0,
      // Not pinned: it moves like any chat and comes to the top when it
      // sends a reminder.
      pinned: false,
      calendarUnpinned: true,
      archived: false,
      hidden: false,
      mutedUntil: null,
      clearedAt: null,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return true;
  });
  return { chatId, created };
}

/**
 * A meeting reminder in the person's own chat ("Name (You)"): the meeting
 * card with how long is left. [text] is the line for the chat list and the
 * push. Sent by ChitChat Calendar so it counts as unread and rings.
 */
async function postMeetingReminder(uid: string, meeting: Record<string, unknown>, minutes: number, text: string): Promise<void> {
  const chatId = await ensureSelfChat(uid);
  await db.collection('chats').doc(chatId).collection('messages').add({
    senderId: CALENDAR_UID,
    type: 'meeting',
    subtype: 'reminder',
    text,
    meeting: { ...meeting, minutes },
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  });
}

/**
 * A card in the ChitChat Calendar chat (a personal reminder, or a task
 * list's progress): meeting.kind says which, the app draws a card with a
 * live countdown. [text] is the line for the chat list and the push.
 */
export async function postCalendarCard(uid: string, card: Record<string, unknown>, text: string): Promise<void> {
  const { chatId } = await ensureCalendarChat(uid);
  await db.collection('chats').doc(chatId).collection('messages').add({
    senderId: CALENDAR_UID,
    type: 'meeting',
    subtype: 'reminder',
    text,
    meeting: card,
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  });
}
async function postFromBot(uid: string, text: string): Promise<void> {
  const { chatId } = await ensureCalendarChat(uid);
  await db.collection('chats').doc(chatId).collection('messages').add({
    senderId: CALENDAR_UID,
    type: 'text',
    text,
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  });
}

const WELCOME =
  `👋 Hi! I'm ${NAME}.\n\n` +
  "I'll message you here before your meetings and reminders (an hour, 30, 15, 10, 5 and 2 minutes before, and when the time is up), and the chat list shows a countdown to the next one.\n\n" +
  'Add them in the Calendar tab. Write to me any time to see what is coming up.';

/** The app opens the chat at sign-in; the first time it says hello. */
export const openCalendarChat = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  await ensureBotUser();
  const { chatId, created } = await ensureCalendarChat(uid);
  if (created) {
    await postFromBot(uid, WELCOME);
  } else {
    // Rows made when the account was pinned: unpin once (a pin the user
    // sets later is left alone).
    const row = db.doc(`users/${uid}/inbox/${chatId}`);
    const snap = await row.get();
    if (snap.exists && snap.get('calendarUnpinned') !== true) {
      await row.update({ pinned: false, calendarUnpinned: true });
    }
  }
  return { chatId };
});

/** What is coming up for [uid]: meetings and reminders, soonest first. */
async function upcoming(uid: string): Promise<{ at: number; text: string }[]> {
  const now = Date.now();
  const [meetings, reminders] = await Promise.all([
    db.collection('meetings').where('participants', 'array-contains', uid).where('startsAt', '>', Timestamp.fromMillis(now)).orderBy('startsAt').limit(5).get(),
    db.collection(`users/${uid}/reminders`).where('at', '>', Timestamp.fromMillis(now)).orderBy('at').limit(5).get(),
  ]);
  const items = [
    ...meetings.docs
      .filter((d) => d.get('status') !== 'ended')
      .map((d) => ({ at: (d.get('startsAt') as Timestamp).toMillis(), text: `🗓 ${d.get('title') ?? 'Meeting'}` })),
    ...reminders.docs.map((d) => ({ at: (d.get('at') as Timestamp).toMillis(), text: `⏰ ${d.get('title') ?? 'Reminder'}` })),
  ];
  return items.sort((a, b) => a.at - b.at).slice(0, 6);
}

/** Written to by the user: answer like a friend would, with the plan. */
export const onCalendarChatMessage = onDocumentCreated(
  { database: FIRESTORE_DATABASE_ID, document: 'chats/{chatId}/messages/{messageId}', region: REGION, retry: false },
  async (event) => {
    if (!event.params.chatId.includes(CALENDAR_UID)) return;
    const m = event.data?.data() as { senderId?: string; text?: string | null; type?: string } | undefined;
    const uid = m?.senderId;
    if (!uid || uid === CALENDAR_UID || uid === 'system') return;
    const text = (m?.text ?? '').trim().toLowerCase();
    const items = await upcoming(uid);
    const hello = /^(hi|hey|hello|howzit|sawubona|dumela|good (morning|afternoon|evening))\b/.test(text);
    const thanks = /\b(thanks|thank you|ke a leboga|ngiyabonga)\b/.test(text);
    let reply: string;
    if (thanks) {
      reply = "You're welcome! I'll keep an eye on your calendar. 🙂";
    } else if (items.length === 0) {
      reply = `${hello ? 'Hi! ' : ''}Nothing is coming up on your calendar. Add a meeting or a reminder in the Calendar tab and I'll remind you before it starts.`;
    } else {
      const lines = items.map((i) => `• ${i.text} · ${clock(i.at)} (${inLabel(i.at)})`);
      reply = `${hello ? 'Hi! ' : ''}Here's what's coming up:\n${lines.join('\n')}`;
    }
    await postFromBot(uid, reply);
  },
);


/** First notice time for something at [atMs]: the job picks it up then. */
export function firstNoticeAt(atMs: number): Timestamp {
  return Timestamp.fromMillis(atMs - NOTICE_MINUTES[0] * 60000);
}

function noticeText(kind: 'meeting' | 'reminder', title: string, atMs: number, minutes: number, now: number, extra: string): string {
  if (minutes === 0) {
    return kind === 'meeting'
      ? `🔔 Time's up: "${title}" is starting now.${extra}`
      : `🔔 Time's up: "${title}".${extra}`;
  }
  const icon = kind === 'meeting' ? '🗓' : '⏰';
  const verb = kind === 'meeting' ? 'starts' : 'is';
  return `${icon} Reminder: "${title}" ${verb} ${inLabel(atMs, now)}, at ${clock(atMs)}.${extra}`;
}

/**
 * Every minute: messages in the ChitChat Calendar chat at 60, 30, 15, 10, 5
 * and 2 minutes before each meeting and reminder, and when the time is up.
 * nextNoticeAt says when a document needs the job next; noticesSent which
 * points already went out (each goes out once).
 */
export const calendarReminders = onSchedule(
  { schedule: 'every 1 minutes', region: SCHEDULER_REGION, timeoutSeconds: 120 },
  async () => {
    const now = Date.now();
    const due = Timestamp.fromMillis(now);
    await ensureBotUser();

    type Item = {
      ref: FirebaseFirestore.DocumentReference; at: number; send: number; people: string[]; text: string;
      /** Meetings: the card for each person's own chat. */
      meeting?: Record<string, unknown>;
      /** Personal reminders: the card in the ChitChat Calendar chat. */
      card?: Record<string, unknown>;
    };
    const work: Item[] = [];

    /** Claims the due notice in a transaction (two runs never both send). */
    async function claim(ref: FirebaseFirestore.DocumentReference, atField: string): Promise<{ at: number; send: number } | null> {
      return db.runTransaction(async (tx) => {
        const fresh = await tx.get(ref);
        const next = fresh.get('nextNoticeAt') as Timestamp | undefined;
        if (!fresh.exists || !next || next.toMillis() > now) return null;
        const at = (fresh.get(atField) as Timestamp).toMillis();
        const p = plan(at, (fresh.get('noticesSent') as number[] | undefined) ?? [], now);
        tx.update(ref, { noticesSent: p.sent, nextNoticeAt: p.next ?? FieldValue.delete() });
        // Long past (the job was off): just close it.
        if (p.send === null || at < now - 10 * 60000) return null;
        return { at, send: p.send };
      });
    }

    // Sends what was claimed so far. Each part sends its own, so a failing
    // query in one never drops notices already claimed in the other.
    const flush = async () => {
      const batch = work.splice(0);
      await Promise.all(batch.flatMap((w) => w.people.map((u) =>
        // Meetings: in each person's own chat; reminders: ChitChat Calendar.
        (w.meeting
          ? postMeetingReminder(u, w.meeting, w.send, w.text.split('\n')[0])
          : w.card ? postCalendarCard(u, w.card, w.text.split('\n')[0]) : postFromBot(u, w.text))
          .catch((err) => log.warn('calendar notice failed', { err: String(err) })))));
      return batch.length;
    };
    let sent = 0;

    try {
    const meetings = await db.collection('meetings').where('nextNoticeAt', '<=', due).limit(200).get();
    for (const doc of meetings.docs) {
      const c = await claim(doc.ref, 'startsAt');
      if (!c || doc.get('status') === 'ended') continue;
      const title = (doc.get('title') as string | undefined) ?? 'Meeting';
      const where = doc.get('type') === 'in-person' ? (doc.get('location.name') as string | undefined) : 'Online (ChitChat call)';
      const people = (doc.get('participants') as string[] | undefined) ?? [];
      work.push({
        ref: doc.ref, at: c.at, send: c.send, people,
        text: noticeText('meeting', title, c.at, c.send, now, (where ? `\n📍 ${where}` : '') + (doc.get('repeat.label') ? `\n🔁 ${doc.get('repeat.label') as string}` : '')),
        meeting: {
          meetingId: doc.id, title, startsAt: c.at,
          endsAt: (doc.get('endsAt') as Timestamp | undefined)?.toMillis() ?? c.at,
          type: doc.get('type') ?? 'online', location: doc.get('location') ?? null,
          organizerId: doc.get('organizerId') ?? null, organizerName: doc.get('organizerName') ?? null,
          people: people.length,
          repeat: (doc.get('repeat.label') as string | undefined) ?? null,
        },
      });
    }

    } catch (err) {
      log.error('calendar meetings failed', { err: String(err) });
    }
    sent += await flush();

    try {
    const reminders = await db.collectionGroup('reminders').where('nextNoticeAt', '<=', due).limit(300).get();
    for (const doc of reminders.docs) {
      const uid = doc.ref.parent.parent?.id;
      if (!uid || doc.ref.parent.parent?.parent.id !== 'users') continue;
      const c = await claim(doc.ref, 'at');
      if (!c) continue;
      const title = (doc.get('title') as string | undefined) ?? 'Reminder';
      const note = (doc.get('note') as string | undefined) ?? '';
      work.push({
        ref: doc.ref, at: c.at, send: c.send, people: [uid],
        text: noticeText('reminder', title, c.at, c.send, now, note ? `\n📝 ${note}` : ''),
        card: { kind: 'reminder', reminderId: doc.id, title, note: note || null, startsAt: c.at, endsAt: c.at, minutes: c.send },
      });
    }

    } catch (err) {
      log.error('calendar reminders failed', { err: String(err) });
    }
    sent += await flush();
    if (sent) log.info('calendar notices', { sent });
    // Task lists in chats: progress messages and reminders before they end.
    await runTaskJobs(now, postCalendarCard).catch((err) => log.error('task jobs failed', { err: String(err) }));
  },
);
