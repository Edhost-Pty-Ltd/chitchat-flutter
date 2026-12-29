// ─── Message fan-out ─────────────────────────────────────────────────────────
// Clients write messages straight to chats/{chatId}/messages/{messageId}
// (offline-capable, the doc id is the client's idempotency key, and the rules
// enforce sender, membership and shape). This trigger does what the client is
// not trusted to do: previews, unread counters, push, stats and auto-reply.
import { bumpStat } from '../status/status.service';
import { detectMassMessaging } from '../security/scam';
import { onDocumentCreated, onDocumentUpdated } from 'firebase-functions/v2/firestore';
import { onRequest } from 'firebase-functions/v2/https';
import { randomBytes } from 'node:crypto';
import { z } from 'zod';
import { FieldValue, Timestamp, type DocumentSnapshot } from 'firebase-admin/firestore';
import { bucket, db, rtdb } from '../config/firebase_admin';
import { APNS_KEY_P8, REGION, FIRESTORE_DATABASE_ID } from '../config/environment';
import { apnsSound, soundFor, type SoundPrefs } from '../notifications/sounds';
import { devicesFor, senderBasics, senderFields, sendFcm, sendIosAlert, type DeviceRow } from '../notifications/notifications.service';
import { maybeAutoRespond } from '../business/business.service';
import { log } from '../utils/logger';
import { safeEqualHex, sha256 } from '../security/security.service';
import { registerTaskList, type TaskListPayload } from '../tasks/tasks.service';
import { ANONYMOUS, anonymousSenderOf } from './anonymous.service';
import { newMessageStamps } from './disappearing';

export interface MessageDoc {
  senderId: string;
  type: string;
  subtype?: string | null;
  text?: string | null;
  media?: { fileName?: string | null; path?: string | null; thumbPath?: string | null } | null;
  createdAt?: Timestamp;
  deletedForEveryone?: boolean;
  deliveredTo?: Record<string, unknown>;
  readBy?: Record<string, unknown>;
  reactions?: Record<string, string>;
  /** Voice note, photo or video the recipient can open once. */
  viewOnce?: boolean;
  /** Who opened a view-once message (uid -> time). */
  openedBy?: Record<string, unknown>;
  /** A reply to someone's status (the status it answers). */
  statusReply?: Record<string, unknown> | null;
  /** A task list (type 'tasks'). */
  tasks?: TaskListPayload | null;
  /** A shared reminder (type 'reminder'). */
  reminder?: ChatReminderPayload | null;
  /** Group members @mentioned in the text. */
  mentions?: string[] | null;
  /** Set by a broadcast list send (Business). */
  broadcastListId?: string | null;
  /** Server-set: the same text went to many chats (scam.ts). */
  suspected?: boolean;
}

export interface ChatReminderPayload {
  title?: string;
  note?: string | null;
  at?: Timestamp;
  /** Everyone in the chat (default), or only the sender. */
  everyone?: boolean;
}

/** users/{uid}/reminders id for a reminder card (one per person). */
const chatReminderId = (messageId: string) => `chat_${messageId}`;

/**
 * A reminder card in a chat: add it to the personal reminders of everyone it
 * is for, so ChitChat Calendar messages each of them before it (calendar_bot
 * calendarReminders: 60, 30, 15, 10, 5, 2 minutes before and at the time).
 */
async function registerChatReminder(
  chatId: string,
  messageId: string,
  message: MessageDoc,
  members: string[],
  senderName: string,
  chatName: string | null,
): Promise<number> {
  const r = message.reminder;
  const atMs = r?.at?.toMillis?.();
  if (!r || !atMs || atMs <= Date.now()) return 0;
  const people = r.everyone === false ? [message.senderId] : members;
  const title = (r.title ?? '').trim().slice(0, 200) || 'Reminder';
  const note = (r.note ?? '').trim().slice(0, 800);
  const batch = db.batch();
  for (const uid of people) {
    const mine = uid === message.senderId;
    const from = mine ? (chatName ? `In ${chatName}` : '') : `From ${senderName}${chatName ? ` in ${chatName}` : ''}`;
    batch.set(db.doc(`users/${uid}/reminders/${chatReminderId(messageId)}`), {
      title,
      note: [note, from].filter(Boolean).join('\n').slice(0, 1000),
      at: r.at,
      nextNoticeAt: Timestamp.fromMillis(atMs - 60 * 60000),
      noticesSent: [],
      createdAt: FieldValue.serverTimestamp(),
      chatId,
      messageId,
    });
  }
  await batch.commit();
  return people.length;
}

/** The reminder card was deleted for everyone: nobody is reminded any more. */
async function cancelChatReminder(chatId: string, messageId: string): Promise<void> {
  const chat = await db.collection('chats').doc(chatId).get();
  const members: string[] = chat.get('members') ?? [];
  const batch = db.batch();
  for (const uid of members) batch.delete(db.doc(`users/${uid}/reminders/${chatReminderId(messageId)}`));
  await batch.commit();
}

/** Same labels as the RN server's previewBody(). */
export function previewBody(m: MessageDoc): string {
  if (m.deletedForEveryone) return 'This message was deleted';
  if (m.text) return m.text.length > 200 ? `${m.text.slice(0, 197)}...` : m.text;
  switch (m.type) {
    case 'image': return m.viewOnce ? '📷 View once photo' : '📷 Photo';
    case 'video': return m.viewOnce ? '🎥 View once video' : '🎥 Video';
    case 'voice': return m.viewOnce ? '🎤 View once voice message' : '🎤 Voice message';
    case 'file': return `📎 ${m.media?.fileName ?? 'File'}`;
    case 'sticker': return 'Sticker';
    case 'gif': return 'GIF';
    case 'location': return '📍 Location';
    case 'catalog': return '🛍️ Product';
    case 'poll': return '📊 Poll';
    case 'order': return '🛒 Order';
    case 'contact': return '👤 Contact';
    case 'meeting': return '📅 Meeting invitation';
    case 'tasks': {
      const n = m.tasks?.items?.length ?? 0;
      return `📝 ${m.tasks?.title || 'Task list'}${n ? ` · ${n} task${n === 1 ? '' : 's'}` : ''}`;
    }
    case 'reminder': return `⏰ ${m.reminder?.title || 'Reminder'}`;
    case 'call': return '📞 Call';
    default: return 'New message';
  }
}


/** How long a push waits for a presence read before it goes out anyway. */
const PRESENCE_TIMEOUT_MS = 1000;

/**
 * Is the recipient looking at this chat right now? (RTDB presence/{uid}/activeChat)
 * The Realtime Database is in europe-west1 and its connection can be cold
 * after the instance sat idle, so this gives up after PRESENCE_TIMEOUT_MS and
 * answers null: a notification for an open chat is better than a late one.
 */
async function viewingChat(uid: string, chatId: string): Promise<boolean | null> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    // Never rejects: a read that fails after the timeout won it must not
    // become an unhandled rejection.
    // activeChat/{uid} (current app); old versions kept it in presence/{uid}.
    const read = Promise.all([rtdb().ref(`presence/${uid}`).get(), rtdb().ref(`activeChat/${uid}`).get()]).then(
      ([p, a]) => {
        const v = p.val() as { online?: boolean; activeChat?: string } | null;
        const active = (a.val() as string | null) ?? v?.activeChat;
        return !!v?.online && active === chatId;
      },
      () => false,
    );
    const giveUp = new Promise<null>((resolve) => {
      timer = setTimeout(() => resolve(null), PRESENCE_TIMEOUT_MS);
    });
    return await Promise.race([read, giveUp]);
  } catch {
    return false;
  } finally {
    clearTimeout(timer);
  }
}

/**
 * One-time delivery codes for the iPhone recipients of a message: the code
 * goes in their push, its SHA-256 on the message (`ackHash.<uid>`), so the
 * notification extension can mark it delivered without a sign-in.
 */
async function deliveryCodesFor(
  chatId: string,
  messageId: string,
  devices: DeviceRow[],
  box: 'messages' | 'hidden' = 'messages',
): Promise<{ codes: Record<string, string>; url: string }> {
  const uids = [...new Set(devices.filter((d) => d.platform === 'ios').map((d) => d.uid))];
  const project = process.env.GCLOUD_PROJECT ?? process.env.GCP_PROJECT ?? '';
  const url = process.env.FUNCTIONS_EMULATOR === 'true'
    ? `http://127.0.0.1:5001/${project}/${REGION.value()}/ackDelivery`
    : `https://${REGION.value()}-${project}.cloudfunctions.net/ackDelivery`;
  if (uids.length === 0) return { codes: {}, url };
  const codes: Record<string, string> = {};
  const hashes: Record<string, string> = {};
  for (const uid of uids) {
    const code = randomBytes(24).toString('base64url');
    codes[uid] = code;
    hashes[`ackHash.${uid}`] = sha256(code);
  }
  try {
    // Written before the push leaves, so the extension never races it.
    await db.doc(`chats/${chatId}/${box}/${messageId}`).update(hashes);
    return { codes, url };
  } catch (err) {
    log.warn('delivery codes not saved', { err: String(err) });
    return { codes: {}, url };
  }
}

const ackSchema = z.object({
  chatId: z.string().regex(/^[A-Za-z0-9_\-]{1,200}$/),
  messageId: z.string().regex(/^[A-Za-z0-9_\-]{1,200}$/),
  uid: z.string().regex(/^[A-Za-z0-9]{1,128}$/),
  code: z.string().regex(/^[A-Za-z0-9_\-]{32}$/),
}).strict();

/**
 * The iPhone notification extension: "this phone has the message" (the second
 * tick). No sign-in in the extension, so the one-time code from the push is
 * the proof; it works once.
 */
export const ackDelivery = onRequest({ region: REGION, maxInstances: 50, cors: false }, async (req, res) => {
  if (req.method !== 'POST') {
    res.status(405).end();
    return;
  }
  const parsed = ackSchema.safeParse(req.body);
  if (!parsed.success) {
    res.status(400).json({ ok: false });
    return;
  }
  const { chatId, messageId, uid, code } = parsed.data;
  // A hidden group message lives in chats/{chatId}/hidden (same ids).
  const main = db.doc(`chats/${chatId}/messages/${messageId}`);
  const ref = (await main.get()).exists ? main : db.doc(`chats/${chatId}/hidden/${messageId}`);
  const ok = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const expected = snap.get(`ackHash.${uid}`) as string | undefined;
    if (!snap.exists || !expected || !safeEqualHex(expected, sha256(code))) return false;
    const update: Record<string, unknown> = { [`ackHash.${uid}`]: FieldValue.delete() };
    if (!snap.get(`deliveredTo.${uid}`)) update[`deliveredTo.${uid}`] = FieldValue.serverTimestamp();
    tx.update(ref, update);
    return true;
  });
  res.status(ok ? 200 : 403).json({ ok });
});

interface NewMessagePush {
  chatId: string;
  messageId: string;
  message: MessageDoc;
  chat: DocumentSnapshot;
  sender: DocumentSnapshot;
  recipients: string[];
  isGroup: boolean;
  /** Where the message is: hidden group messages are in chats/{id}/hidden. */
  box?: 'messages' | 'hidden';
}

/**
 * Notify the recipients who should hear about a new message. Lookups run at
 * the same time (they used to run one after another), so the notification
 * leaves as early as possible.
 */
async function pushNewMessage(
  p: NewMessagePush,
): Promise<SendResult & { targets: number; presenceTimeouts: number }> {
  const { chatId, sender, recipients, isGroup } = p;
  // The iOS notification extension needs a URL for the sender's photo, which
  // costs a Cloud Storage call. Start it now; only iPhones wait for it.
  const withPhotoUrl = senderFields(sender).catch(() => senderBasics(sender));
  const [inboxSnaps, settingsSnaps, devices] = await Promise.all([
    // Muted chats (users/{uid}/inbox/{chatId}.mutedUntil).
    db.getAll(...recipients.map((m) => db.doc(`users/${m}/inbox/${chatId}`))),
    // Settings > Notifications: message / group alerts on or off, and
    // whether the text is shown (users/{uid}/private/settings.notifications).
    db.getAll(...recipients.map((m) => db.doc(`users/${m}/private/settings`))),
    devicesFor(recipients),
  ]);
  const now = Date.now();
  // uid -> show the message text in the notification.
  const showText = new Map<string, boolean>();
  // uid -> the sound id they picked for this chat (absent: the phone's default).
  const sounds = new Map<string, string>();
  recipients.forEach((uid, i) => {
    const until = inboxSnaps[i].get('mutedUntil') as Timestamp | null | undefined;
    if (until && until.toMillis() >= now) return;
    const n = (settingsSnaps[i].get('notifications') ?? {}) as { messages?: boolean; groups?: boolean; showPreview?: boolean } & SoundPrefs;
    if ((isGroup ? n.groups : n.messages) === false) return;
    showText.set(uid, n.showPreview !== false);
    const sound = soundFor(n as SoundPrefs, chatId, isGroup);
    if (sound) sounds.set(uid, sound);
  });

  // No push for a chat the recipient has open. Only iPhone owners need the
  // server to check, because iOS shows the alert itself; the Android app
  // already drops the banner for the chat on screen. Big groups skip it.
  const iphoneOwners = new Set(devices.filter((d) => d.platform === 'ios').map((d) => d.uid));
  const ask = recipients.length <= 20 ? [...showText.keys()].filter((uid) => iphoneOwners.has(uid)) : [];
  const answers = await Promise.all(ask.map((uid) => viewingChat(uid, chatId)));
  ask.forEach((uid, i) => {
    if (answers[i] === true) showText.delete(uid);
  });

  let result: SendResult = { sent: 0 };
  if (showText.size > 0) {
    const anyIphone = devices.some((d) => d.platform === 'ios' && showText.has(d.uid));
    const fields = anyIphone ? await withPhotoUrl : senderBasics(sender);
    result = await sendMessagePush(p, fields, showText, devices, sounds);
  }
  // Cloud Run slows the CPU once the function returns: let the Storage call end first.
  await withPhotoUrl;
  return { targets: showText.size, ...result, presenceTimeouts: answers.filter((a) => a === null).length };
}

/** How many devices accepted, and when FCM / APNs last accepted one. */
interface SendResult {
  sent: number;
  fcmAt?: number;
  apnsAt?: number;
}

/** Build the payloads and hand them to FCM (Android) and APNs (iPhones). */
async function sendMessagePush(
  p: NewMessagePush,
  fields: Record<string, string>,
  showText: Map<string, boolean>,
  devices: DeviceRow[],
  sounds: Map<string, string>,
): Promise<SendResult> {
  const { chatId, messageId, message, chat, isGroup } = p;
  const at: { fcm?: number; apns?: number } = {};
  const stamp = (k: 'fcm' | 'apns') => (n: number) => {
    if (n > 0) at[k] = Date.now();
    return n;
  };
  const senderName = fields.senderName;
  const title = isGroup ? ((chat.get('groupName') as string | undefined) ?? 'Group') : senderName;
  // iPhones mark the message delivered from the notification extension (the
  // app may be closed): each recipient gets a one-time code, only its hash
  // is kept on the message (functions ackDelivery checks it).
  const ack = await deliveryCodesFor(chatId, messageId, devices, p.box ?? 'messages');
  const data = (body: string, uid?: string) => ({
    type: 'message', chatId, messageId, senderId: message.senderId, isGroup: String(isGroup),
    title, body, ...fields, senderName,
    ...(uid && ack.codes[uid] ? { ackUid: uid, ackCode: ack.codes[uid], ackUrl: ack.url } : {}),
    // Android draws its own notification, so it needs the chosen sound id.
    ...(uid && sounds.has(uid) ? { sound: sounds.get(uid)! } : {}),
  });
  // Android gets data only: the app draws the notification itself so it
  // can show the sender's photo and an inline Reply box. iOS gets an alert
  // in the MESSAGE category, which carries the Reply action.
  const build = (body: string) => (d: DeviceRow) => d.platform === 'android'
    ? {
        data: data(body, d.uid),
        android: { priority: 'high' as const, ttl: 24 * 3600 * 1000 },
      }
    : {
        notification: { title, body },
        data: data(body, d.uid),
        apns: {
          payload: { aps: { sound: apnsSound(sounds.get(d.uid)), threadId: chatId, mutableContent: true, category: 'MESSAGE' } },
          headers: { 'apns-push-type': 'alert', 'apns-priority': '10' },
        },
      };
  // iPhones with an APNs token get the notification straight from APNs;
  // Android (and older iPhone builds) through FCM.
  const send = async (uids: string[], body: string) => {
    if (uids.length === 0) return 0;
    const mine = devices.filter((d) => uids.includes(d.uid));
    const viaApns = mine.filter((d) => d.platform === 'ios' && d.apnsToken);
    // One APNs send per person: each carries that person's delivery code.
    const apnsBy = new Map<string, DeviceRow[]>();
    for (const d of viaApns) apnsBy.set(d.uid, [...(apnsBy.get(d.uid) ?? []), d]);
    const [fcm, ...apns] = await Promise.all([
      sendFcm(mine.filter((d) => !viaApns.includes(d)), build(body)).then(stamp('fcm')),
      ...[...apnsBy].map(([uid, ds]) =>
        sendIosAlert(ds, { title, body, data: data(body, uid), threadId: chatId, category: 'MESSAGE', sound: apnsSound(sounds.get(uid)) }).then(stamp('apns'))),
    ]);
    return fcm + apns.reduce((a, b) => a + b, 0);
  };
  const targets = [...showText.keys()];
  const preview = previewBody(message);
  const [withText, withoutText] = await Promise.all([
    send(targets.filter((uid) => showText.get(uid)), isGroup ? `${senderName}: ${preview}` : preview),
    send(targets.filter((uid) => !showText.get(uid)), isGroup ? `${senderName}: New message` : 'New message'),
  ]);
  return { sent: withText + withoutText, fcmAt: at.fcm, apnsAt: at.apns };
}

export const onMessageCreated = onDocumentCreated(
  {
    database: FIRESTORE_DATABASE_ID,
    document: 'chats/{chatId}/messages/{messageId}',
    region: REGION,
    retry: false,
    secrets: [APNS_KEY_P8],
    // 0 = scales to zero (no idle cost), as deployed. 1 keeps one instance
    // warm: in the logs a message that had to start a new instance took about
    // 3 s against 0.3 s on a warm one, but the idle instance is billed
    // (Cloud Run pricing). Raising it needs `firebase deploy --force`.
    minInstances: 0,
  },
  async (event) => {
    const startedAt = Date.now();
    const snap = event.data;
    if (!snap) return;
    const { chatId, messageId } = event.params;
    const message = snap.data() as MessageDoc;
    const isSystem = message.senderId === 'system' || message.type === 'system';
    // A reply to a status counts in the owner's Status insights.
    const repliedTo = (message.statusReply as { statusId?: unknown; ownerId?: unknown } | null | undefined);
    if (repliedTo && typeof repliedTo.statusId === 'string' && repliedTo.ownerId !== message.senderId) {
      await bumpStat(repliedTo.statusId, 'replies').catch((err) => log.warn('status reply count failed', { err: String(err) }));
    }
    const chatRef = db.collection('chats').doc(chatId);
    // The sender's profile is only for the push; read it with the chat.
    const [chat, sender] = await Promise.all([
      chatRef.get(),
      isSystem ? null : db.collection('users').doc(message.senderId).get(),
    ]);
    if (!chat.exists) return;
    const members: string[] = chat.get('members') ?? [];
    const isGroup = chat.get('type') === 'group';
    const at = message.createdAt ?? Timestamp.now();
    // Server-owned: when it disappears (the chat's timer) and a poll's reminder time.
    const stamps = newMessageStamps(message, chat.get('disappearAfterSec'), at);
    if (Object.keys(stamps).length > 0) {
      await snap.ref.update(stamps).catch((err) => log.warn('message stamps failed', { chatId, err: String(err) }));
    }
    // Anonymous: the real sender gets no unread bump and no push either.
    const anonymous = message.senderId === ANONYMOUS;
    const realSender = anonymous ? await anonymousSenderOf(chatId, messageId) : message.senderId;
    // Who blocked the sender? They get no unread bump, no un-hide and no push.
    const others = members.filter((m) => m !== message.senderId && m !== realSender);
    const blockSnaps = isSystem || others.length === 0
      ? []
      : await db.getAll(...others.map((m) => db.doc(`users/${m}/blocked/${message.senderId}`)));
    const blockedBy = new Set(blockSnaps.filter((s) => s.exists).map((s) => s.ref.parent.parent!.id));

    const lastMessage = {
      id: messageId,
      text: previewBody(message),
      type: message.type,
      senderId: message.senderId,
      at,
      // The chat list shows the status icon before a reply to a status.
      // Always written (false too): the inbox row is merged, so a missing
      // key would keep the flag of an earlier status reply on a plain text.
      statusReply: !!message.statusReply,
      hidden: false,
    };

    // @mentioned members: the chat list shows "@" until they read it.
    const mentioned = new Set(isGroup && Array.isArray(message.mentions) ? message.mentions : []);
    // Chat list previews and unread counts.
    const writePreviews = async () => {
      const writer = db.bulkWriter();
      void writer.update(chatRef, { lastMessage, updatedAt: at });
      for (const uid of members) {
        if (blockedBy.has(uid)) continue;
        const isSender = uid === message.senderId || uid === realSender;
        void writer.set(
          db.doc(`users/${uid}/inbox/${chatId}`),
          {
            lastMessage,
            updatedAt: at,
            hidden: false,
            ...(isSender || isSystem ? {} : { unreadCount: FieldValue.increment(1) }),
            ...(!isSender && mentioned.has(uid) ? { mentioned: true } : {}),
          },
          { merge: true },
        );
      }
      await writer.close();
      return Date.now() - startedAt;
    };
    // Kept out of the preview batch: this document also takes a write for
    // every delivered and read receipt (onMessageUpdated), and retries on it
    // must not hold up the chat list.
    const countSent = async () => {
      if (isSystem || anonymous || message.type === 'call') return;
      await db.doc(`users/${message.senderId}/stats/counters`).set({ messagesSent: FieldValue.increment(1) }, { merge: true });
    };

    // A new task list: its reminders and progress notes (tasks.service).
    if (message.type === 'tasks' && !message.subtype && message.tasks) {
      await registerTaskList(chatId, messageId, message.senderId, message.tasks, at, members)
        .catch((err) => log.warn('task list register failed', { chatId, err: String(err) }));
    }
    // A reminder card: into everyone's reminders (ChitChat Calendar).
    if (message.type === 'reminder' && message.reminder && sender) {
      const senderName = (sender.get('displayName') as string | undefined) ?? (sender.get('phoneNumber') as string | undefined) ?? 'Someone';
      const chatName = isGroup ? ((chat.get('groupName') as string | undefined) ?? null) : null;
      await registerChatReminder(chatId, messageId, message, members, senderName, chatName)
        .catch((err) => log.warn('chat reminder register failed', { chatId, err: String(err) }));
    }
    // Scam heuristics: the same text to many chats in a few minutes. Warn, never block.
    if (!isSystem && !anonymous && message.type === 'text' && message.text && !message.broadcastListId && members.length > 1) {
      await detectMassMessaging(chatId, messageId, message.senderId, message.text)
        .catch((err) => log.warn('mass message check failed', { chatId, err: String(err) }));
    }
    if (isSystem || !sender) {
      await writePreviews();
      return;
    }

    // The push does not wait for the previews: both go out at once.
    const recipients = others.filter((m) => !blockedBy.has(m));
    const push = recipients.length === 0
      ? Promise.resolve(null)
      : pushNewMessage({ chatId, messageId, message, chat, sender, recipients, isGroup });
    const [previews, pushed, counted] = await Promise.allSettled([writePreviews(), push, countSent()]);
    if (pushed.status === 'rejected') {
      log.warn('message push failed', { chatId, err: String(pushed.reason) });
    } else if (pushed.value) {
      // triggerDelayMs: message written -> function started (event delivery,
      // instance start). The others count from the function start: fcmMs
      // (Android) / apnsMs (iPhone) until accepted, previewsMs until the
      // chat list rows were written.
      const { targets, sent, fcmAt, apnsAt, presenceTimeouts } = pushed.value;
      log.info('message push', {
        chatId,
        targets,
        sent,
        triggerDelayMs: startedAt - Date.parse(event.time),
        fcmMs: fcmAt ? fcmAt - startedAt : null,
        apnsMs: apnsAt ? apnsAt - startedAt : null,
        previewsMs: previews.status === 'fulfilled' ? previews.value : null,
        presenceTimeouts,
      });
    }
    if (counted.status === 'rejected') log.warn('sent counter failed', { chatId, err: String(counted.reason) });
    if (previews.status === 'rejected') throw previews.reason;

    if (!isGroup) {
      await maybeAutoRespond(chatId, members, message).catch((err) => log.warn('auto-responder failed', { err: String(err) }));
    }
  },
);

/**
 * A hidden group message (chats/{chatId}/hidden): the chat list preview,
 * unread count and push go to its audience only. The chat document's own
 * lastMessage is left alone, since every member reads it.
 */
export const onHiddenMessageCreated = onDocumentCreated(
  {
    database: FIRESTORE_DATABASE_ID,
    document: 'chats/{chatId}/hidden/{messageId}',
    region: REGION,
    retry: false,
    secrets: [APNS_KEY_P8],
    minInstances: 0,
  },
  async (event) => {
    const snap = event.data;
    if (!snap) return;
    const { chatId, messageId } = event.params;
    const message = snap.data() as MessageDoc & { audience?: string[] };
    const [chat, sender] = await Promise.all([
      db.collection('chats').doc(chatId).get(),
      db.collection('users').doc(message.senderId).get(),
    ]);
    if (!chat.exists || !sender.exists) return;
    const members = new Set<string>(chat.get('members') ?? []);
    // Only current members of the audience (someone may have left since).
    const audience = [...new Set(message.audience ?? [])].filter((u) => members.has(u));
    const others = audience.filter((u) => u !== message.senderId);
    const blockSnaps = others.length === 0
      ? []
      : await db.getAll(...others.map((m) => db.doc(`users/${m}/blocked/${message.senderId}`)));
    const blockedBy = new Set(blockSnaps.filter((s) => s.exists).map((s) => s.ref.parent.parent!.id));
    const at = message.createdAt ?? Timestamp.now();
    const stamps = newMessageStamps(message, chat.get('disappearAfterSec'), at);
    if (stamps.expiresAt) await snap.ref.update({ expiresAt: stamps.expiresAt }).catch((err) => log.warn('hidden stamps failed', { chatId, err: String(err) }));
    const lastMessage = { id: messageId, text: previewBody(message), type: message.type, senderId: message.senderId, at, hidden: true, statusReply: false };
    const writer = db.bulkWriter();
    for (const uid of audience) {
      if (blockedBy.has(uid)) continue;
      void writer.set(
        db.doc(`users/${uid}/inbox/${chatId}`),
        {
          lastMessage,
          updatedAt: at,
          hidden: false,
          ...(uid === message.senderId ? {} : { unreadCount: FieldValue.increment(1) }),
          ...(uid !== message.senderId && (message.mentions ?? []).includes(uid) ? { mentioned: true } : {}),
        },
        { merge: true },
      );
    }
    const recipients = others.filter((u) => !blockedBy.has(u));
    const [previews, pushed] = await Promise.allSettled([
      writer.close(),
      recipients.length === 0
        ? Promise.resolve(null)
        : pushNewMessage({ chatId, messageId, message, chat, sender, recipients, isGroup: true, box: 'hidden' }),
    ]);
    if (pushed.status === 'rejected') log.warn('hidden message push failed', { chatId, err: String(pushed.reason) });
    if (previews.status === 'rejected') throw previews.reason;
  },
);

/**
 * users/{uid}/inbox/{chatId}.lastReaction for the message author and the
 * reactor: { by, emoji, messageId, snippet, at }. A new reaction also moves
 * the chat to the top (updatedAt). Removing it clears the preview it set.
 */
async function syncReactionPreview(
  chatId: string,
  messageId: string,
  after: MessageDoc,
  before: MessageDoc,
  added: [string, string][],
): Promise<void> {
  if (after.senderId === 'system') return;
  const writer = db.bulkWriter();
  const now = Timestamp.now();
  const snippet = previewBody(after).slice(0, 60);
  for (const [by, emoji] of added) {
    if (!emoji) continue;
    const preview = { lastReaction: { by, emoji, messageId, snippet, at: now }, updatedAt: now };
    for (const uid of new Set([after.senderId, by].filter((u) => u !== ANONYMOUS))) {
      void writer.set(db.doc(`users/${uid}/inbox/${chatId}`), preview, { merge: true });
    }
  }
  // Reactions taken back: drop the preview if it was that one.
  const removed = Object.keys(before.reactions ?? {}).filter((uid) => !(after.reactions ?? {})[uid]);
  for (const by of removed) {
    for (const uid of new Set([after.senderId, by].filter((u) => u !== ANONYMOUS))) {
      const ref = db.doc(`users/${uid}/inbox/${chatId}`);
      const row = await ref.get();
      if (row.get('lastReaction.by') === by && row.get('lastReaction.messageId') === messageId) {
        void writer.update(ref, { lastReaction: FieldValue.delete() });
      }
    }
  }
  await writer.close();
}

/** Receipts, deletes and reactions. */
const STATUS_RANK: Record<string, number> = { sent: 1, delivered: 2, read: 3 };

/**
 * users/{sender}/inbox/{chatId}.lastStatus = { id, status, at }: delivered
 * once every other member's device acknowledged the message (deliveredTo),
 * read once every one of them read it (readBy; the rules let only people
 * who share read receipts write it in one-to-one chats). The app shows it
 * only while that message is the last one, so it never depends on which of
 * this and onMessageCreated runs first. In a transaction, and only upwards
 * (a late "delivered" never replaces "read"; an older message never
 * replaces a newer one).
 */
async function projectReceipts(chatId: string, messageId: string, m: MessageDoc): Promise<void> {
  const chat = await db.collection('chats').doc(chatId).get();
  const others = ((chat.get('members') as string[] | undefined) ?? []).filter((u) => u !== m.senderId);
  if (others.length === 0) return;
  const read = others.every((u) => (m.readBy ?? {})[u]);
  const delivered = others.every((u) => (m.deliveredTo ?? {})[u] || (m.readBy ?? {})[u]);
  const status = read ? 'read' : delivered ? 'delivered' : null;
  if (!status) return;
  const at = m.createdAt?.toMillis() ?? 0;
  const row = db.doc(`users/${m.senderId}/inbox/${chatId}`);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(row);
    if (!snap.exists) return;
    const cur = (snap.get('lastStatus') ?? {}) as { id?: string; status?: string; at?: number };
    if (cur.id === messageId && (STATUS_RANK[cur.status ?? ''] ?? 0) >= STATUS_RANK[status]) return;
    if (cur.id !== messageId && (cur.at ?? 0) > at) return; // a newer message already has receipts
    tx.update(row, { lastStatus: { id: messageId, status, at } });
  });
}

/** True when every member except the sender has opened the message. */
export function openedByAllOthers(members: string[], senderId: string, openedBy: Record<string, unknown> | undefined): boolean {
  const others = members.filter((u) => u !== senderId);
  return others.length > 0 && others.every((u) => !!openedBy?.[u]);
}
/** Deletes the file of a view-once photo or video once all recipients opened it. */
async function deleteViewOnceMedia(chatId: string, messageId: string, before: MessageDoc, after: MessageDoc): Promise<void> {
  // Only react to a new "opened" key, so each message is handled once.
  const fresh = Object.keys(after.openedBy ?? {}).some((u) => !(before.openedBy ?? {})[u]);
  if (!fresh) return;
  const chat = await db.collection('chats').doc(chatId).get();
  if (chat.get('type') !== 'direct') return;
  if (!openedByAllOthers((chat.get('members') as string[]) ?? [], after.senderId, after.openedBy)) return;
  // Only files inside this chat's folder, whatever the document says.
  const prefix = `chats/${chatId}/`;
  const paths = [after.media?.path, after.media?.thumbPath].filter((p): p is string => !!p && p.startsWith(prefix) && !p.includes('..'));
  await Promise.all(paths.map((p) => bucket().file(p).delete({ ignoreNotFound: true })));
  log.info('view once media deleted', { chatId, messageId, files: paths.length });
}
export const onMessageUpdated = onDocumentUpdated(
  { database: FIRESTORE_DATABASE_ID, document: 'chats/{chatId}/messages/{messageId}', region: REGION, retry: false, secrets: [APNS_KEY_P8] },
  async (event) => {
    const before = event.data?.before.data() as MessageDoc | undefined;
    const after = event.data?.after.data() as MessageDoc | undefined;
    if (!before || !after) return;
    const { chatId, messageId } = event.params;

    if (before.type === 'reminder' && !before.deletedForEveryone && after.deletedForEveryone) {
      await cancelChatReminder(chatId, messageId)
        .catch((err) => log.warn('chat reminder cancel failed', { chatId, err: String(err) }));
    }

    // Business analytics: delivered/read counts for the sender.
    const newDelivered = Object.keys(after.deliveredTo ?? {}).filter((k) => !(before.deliveredTo ?? {})[k]).length;
    const newRead = Object.keys(after.readBy ?? {}).filter((k) => !(before.readBy ?? {})[k]).length;
    if ((newDelivered || newRead) && after.senderId !== 'system') {
      await db.doc(`users/${after.senderId}/stats/counters`).set(
        {
          ...(newDelivered ? { messagesDelivered: FieldValue.increment(newDelivered) } : {}),
          ...(newRead ? { messagesRead: FieldValue.increment(newRead) } : {}),
        },
        { merge: true },
      );
    }

    // Chats_Screen ticks: the state of this message on the sender's row.
    if ((newDelivered || newRead) && after.senderId !== 'system') {
      await projectReceipts(chatId, messageId, after).catch((err) =>
        log.warn('receipt projection failed', { chatId, err: String(err) }));
    }

    // Deleted for everyone: refresh the preview if it was the last message.
    if (!before.deletedForEveryone && after.deletedForEveryone) {
      const chatRef = db.collection('chats').doc(chatId);
      const chat = await chatRef.get();
      if (chat.get('lastMessage.id') === messageId) {
        const preview = { ...(chat.get('lastMessage') as object), text: 'This message was deleted', type: 'deleted', statusReply: false };
        const writer = db.bulkWriter();
        void writer.update(chatRef, { lastMessage: preview });
        for (const uid of (chat.get('members') as string[]) ?? []) {
          void writer.set(db.doc(`users/${uid}/inbox/${chatId}`), { lastMessage: preview }, { merge: true });
        }
        await writer.close();
      }
    }

    // View-once photo or video opened by everyone else in the chat: the file
    // is no longer needed, delete it from Storage (direct chats only).
    if (after.viewOnce && (after.type === 'image' || after.type === 'video') && !after.deletedForEveryone) {
      await deleteViewOnceMedia(chatId, messageId, before, after)
        .catch((err) => log.warn('view once cleanup failed', { chatId, messageId, err: String(err) }));
    }
    // A new reaction from someone else: tell the author (unless muted).
    const reactors = Object.entries(after.reactions ?? {}).filter(
      ([uid, emoji]) => uid !== after.senderId && (before.reactions ?? {})[uid] !== emoji,
    );
    // Chat list preview (WhatsApp): the author's and the reactor's rows show
    // the reaction until a newer message arrives (users/{uid}/inbox.lastReaction).
    await syncReactionPreview(chatId, messageId, after, before, reactors).catch((err) =>
      log.warn('reaction preview failed', { chatId, err: String(err) }));
    if (reactors.length > 0 && after.senderId !== 'system') {
      const inbox = await db.doc(`users/${after.senderId}/inbox/${chatId}`).get();
      const until = inbox.get('mutedUntil') as Timestamp | null | undefined;
      if (until && until.toMillis() > Date.now()) return;
      const [reactorUid, emoji] = reactors[0];
      const reactor = await db.collection('users').doc(reactorUid).get();
      const name = (reactor.get('displayName') as string | undefined) ?? 'Someone';
      const devices = await devicesFor([after.senderId]);
      const body = `Reacted ${emoji} to your message`;
      await Promise.all([
        sendFcm(devices.filter((d) => !(d.platform === 'ios' && d.apnsToken)), () => ({
          notification: { title: name, body },
          data: { type: 'reaction', chatId, messageId },
          android: { notification: { channelId: 'messages', tag: `${chatId}-r` } },
        })),
        sendIosAlert(devices, { title: name, body, data: { type: 'reaction', chatId, messageId, ...(await senderFields(reactor)) }, threadId: chatId }),
      ]).catch(() => undefined);
    }
  },
);
