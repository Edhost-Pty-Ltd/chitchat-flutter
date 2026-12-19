// ─── Message fan-out ─────────────────────────────────────────────────────────
// Clients write messages straight to chats/{chatId}/messages/{messageId}
// (offline-capable, the doc id is the client's idempotency key, and the rules
// enforce sender, membership and shape). This trigger does what the client is
// not trusted to do: previews, unread counters, push, stats and auto-reply.
import { onDocumentCreated, onDocumentUpdated } from 'firebase-functions/v2/firestore';
import { FieldValue, Timestamp, type DocumentSnapshot } from 'firebase-admin/firestore';
import { db, rtdb } from '../config/firebase_admin';
import { APNS_KEY_P8, REGION, FIRESTORE_DATABASE_ID } from '../config/environment';
import { devicesFor, senderBasics, senderFields, sendFcm, sendIosAlert, type DeviceRow } from '../notifications/notifications.service';
import { maybeAutoRespond } from '../business/business.service';
import { log } from '../utils/logger';

export interface MessageDoc {
  senderId: string;
  type: string;
  subtype?: string | null;
  text?: string | null;
  media?: { fileName?: string | null } | null;
  createdAt?: Timestamp;
  deletedForEveryone?: boolean;
  deliveredTo?: Record<string, unknown>;
  readBy?: Record<string, unknown>;
  reactions?: Record<string, string>;
}

/** Same labels as the RN server's previewBody(). */
export function previewBody(m: MessageDoc): string {
  if (m.deletedForEveryone) return 'This message was deleted';
  if (m.text) return m.text.length > 200 ? `${m.text.slice(0, 197)}...` : m.text;
  switch (m.type) {
    case 'image': return '📷 Photo';
    case 'video': return '🎥 Video';
    case 'voice': return '🎤 Voice message';
    case 'file': return `📎 ${m.media?.fileName ?? 'File'}`;
    case 'location': return '📍 Location';
    case 'catalog': return '🛍️ Product';
    case 'poll': return '📊 Poll';
    case 'order': return '🛒 Order';
    case 'contact': return '👤 Contact';
    case 'meeting': return '📅 Meeting invitation';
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
    const read = rtdb().ref(`presence/${uid}`).get().then(
      (snap) => {
        const v = snap.val() as { online?: boolean; activeChat?: string } | null;
        return !!v?.online && v.activeChat === chatId;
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

interface NewMessagePush {
  chatId: string;
  messageId: string;
  message: MessageDoc;
  chat: DocumentSnapshot;
  sender: DocumentSnapshot;
  recipients: string[];
  isGroup: boolean;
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
  recipients.forEach((uid, i) => {
    const until = inboxSnaps[i].get('mutedUntil') as Timestamp | null | undefined;
    if (until && until.toMillis() >= now) return;
    const n = (settingsSnaps[i].get('notifications') ?? {}) as { messages?: boolean; groups?: boolean; showPreview?: boolean };
    if ((isGroup ? n.groups : n.messages) === false) return;
    showText.set(uid, n.showPreview !== false);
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
    result = await sendMessagePush(p, fields, showText, devices);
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
): Promise<SendResult> {
  const { chatId, messageId, message, chat, isGroup } = p;
  const at: { fcm?: number; apns?: number } = {};
  const stamp = (k: 'fcm' | 'apns') => (n: number) => {
    if (n > 0) at[k] = Date.now();
    return n;
  };
  const senderName = fields.senderName;
  const title = isGroup ? ((chat.get('groupName') as string | undefined) ?? 'Group') : senderName;
  const data = (body: string) => ({
    type: 'message', chatId, messageId, senderId: message.senderId, isGroup: String(isGroup),
    title, body, ...fields, senderName,
  });
  // Android gets data only: the app draws the notification itself so it
  // can show the sender's photo and an inline Reply box. iOS gets an alert
  // in the MESSAGE category, which carries the Reply action.
  const build = (body: string) => (d: DeviceRow) => d.platform === 'android'
    ? {
        data: data(body),
        android: { priority: 'high' as const, ttl: 24 * 3600 * 1000 },
      }
    : {
        notification: { title, body },
        data: data(body),
        apns: {
          payload: { aps: { sound: 'default', threadId: chatId, mutableContent: true, category: 'MESSAGE' } },
          headers: { 'apns-push-type': 'alert', 'apns-priority': '10' },
        },
      };
  // iPhones with an APNs token get the notification straight from APNs;
  // Android (and older iPhone builds) through FCM.
  const send = async (uids: string[], body: string) => {
    if (uids.length === 0) return 0;
    const mine = devices.filter((d) => uids.includes(d.uid));
    const viaApns = mine.filter((d) => d.platform === 'ios' && d.apnsToken);
    const [fcm, apns] = await Promise.all([
      sendFcm(mine.filter((d) => !viaApns.includes(d)), build(body)).then(stamp('fcm')),
      sendIosAlert(viaApns, { title, body, data: data(body), threadId: chatId, category: 'MESSAGE' }).then(stamp('apns')),
    ]);
    return fcm + apns;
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
    // Keep one instance warm. In the logs, a message that had to start a new
    // instance took about 3 s against 0.3 s on a warm one. The idle instance
    // is billed (Cloud Run pricing); 0 lets it scale to zero again.
    minInstances: 1,
  },
  async (event) => {
    const startedAt = Date.now();
    const snap = event.data;
    if (!snap) return;
    const { chatId, messageId } = event.params;
    const message = snap.data() as MessageDoc;
    const isSystem = message.senderId === 'system' || message.type === 'system';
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

    // Who blocked the sender? They get no unread bump, no un-hide and no push.
    const others = members.filter((m) => m !== message.senderId);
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
    };

    // Chat list previews and unread counts.
    const writePreviews = async () => {
      const writer = db.bulkWriter();
      void writer.update(chatRef, { lastMessage, updatedAt: at });
      for (const uid of members) {
        if (blockedBy.has(uid)) continue;
        const isSender = uid === message.senderId;
        void writer.set(
          db.doc(`users/${uid}/inbox/${chatId}`),
          {
            lastMessage,
            updatedAt: at,
            hidden: false,
            ...(isSender || isSystem ? {} : { unreadCount: FieldValue.increment(1) }),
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
      if (isSystem || message.type === 'call') return;
      await db.doc(`users/${message.senderId}/stats/counters`).set({ messagesSent: FieldValue.increment(1) }, { merge: true });
    };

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
    for (const uid of new Set([after.senderId, by])) {
      void writer.set(db.doc(`users/${uid}/inbox/${chatId}`), preview, { merge: true });
    }
  }
  // Reactions taken back: drop the preview if it was that one.
  const removed = Object.keys(before.reactions ?? {}).filter((uid) => !(after.reactions ?? {})[uid]);
  for (const by of removed) {
    for (const uid of new Set([after.senderId, by])) {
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
export const onMessageUpdated = onDocumentUpdated(
  { database: FIRESTORE_DATABASE_ID, document: 'chats/{chatId}/messages/{messageId}', region: REGION, retry: false, secrets: [APNS_KEY_P8] },
  async (event) => {
    const before = event.data?.before.data() as MessageDoc | undefined;
    const after = event.data?.after.data() as MessageDoc | undefined;
    if (!before || !after) return;
    const { chatId, messageId } = event.params;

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

    // Deleted for everyone: refresh the preview if it was the last message.
    if (!before.deletedForEveryone && after.deletedForEveryone) {
      const chatRef = db.collection('chats').doc(chatId);
      const chat = await chatRef.get();
      if (chat.get('lastMessage.id') === messageId) {
        const preview = { ...(chat.get('lastMessage') as object), text: 'This message was deleted', type: 'deleted' };
        const writer = db.bulkWriter();
        void writer.update(chatRef, { lastMessage: preview });
        for (const uid of (chat.get('members') as string[]) ?? []) {
          void writer.set(db.doc(`users/${uid}/inbox/${chatId}`), { lastMessage: preview }, { merge: true });
        }
        await writer.close();
      }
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
