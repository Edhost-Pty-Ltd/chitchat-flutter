// ─── ChitChat Alerts (official account) ──────────────────────────────────────
// A system contact every user has a chat with, used for security messages
// such as OTP verification codes. Mirrors the pattern of chitchat_calendar.
import { onCall } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { directChatId } from '../chats/chats.service';
import { requireSignedIn } from '../utils/validators';
import { log } from '../utils/logger';

export const ALERTS_UID = 'chitchat_alerts';
const NAME = 'ChitChat Alerts';

const WELCOME =
  `🔐 Hi! I'm ${NAME}.\n\n` +
  "I deliver your security codes and important account notifications here — " +
  "safely inside ChitChat, no SMS needed.\n\n" +
  "When you sign in on the web or verify your number, your code will appear here. " +
  "Never share it with anyone.";

async function ensureAlertsUser(): Promise<void> {
  const ref = db.collection('users').doc(ALERTS_UID);
  if ((await ref.get()).exists) return;
  await ref.set({
    displayName: NAME,
    displayNameLower: NAME.toLowerCase(),
    about: 'Official ChitChat account · security codes and alerts',
    photoPath: null,
    accountType: 'official',
    verified: true,
    system: true,
    privacyPublic: {
      profilePhoto: 'Everyone',
      about: 'Everyone',
      lastSeen: 'Nobody',
      calls: 'Nobody',
    },
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
  }, { merge: true });
}

export async function ensureAlertsChat(uid: string): Promise<{ chatId: string; created: boolean }> {
  const chatId = directChatId(uid, ALERTS_UID);
  const chatRef = db.collection('chats').doc(chatId);
  const created = await db.runTransaction(async (tx) => {
    if ((await tx.get(chatRef)).exists) return false;
    tx.set(chatRef, {
      type: 'direct',
      members: [uid, ALERTS_UID].sort(),
      admins: [],
      createdBy: ALERTS_UID,
      official: true,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      lastMessage: null,
    });
    tx.set(db.doc(`users/${uid}/inbox/${chatId}`), {
      chatId,
      type: 'direct',
      otherUid: ALERTS_UID,
      title: null,
      photoPath: null,
      lastMessage: null,
      unreadCount: 0,
      pinned: false,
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

/** Post a message from the Alerts bot into the user's Alerts chat. */
export async function postAlert(uid: string, text: string, data?: Record<string, unknown>): Promise<void> {
  await ensureAlertsUser();
  const { chatId } = await ensureAlertsChat(uid);
  await db.collection('chats').doc(chatId).collection('messages').add({
    senderId: ALERTS_UID,
    type: data ? 'alert' : 'text',
    text,
    ...(data ?? {}),
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  });
}

/**
 * Post a 6-digit OTP code to the user's Alerts chat.
 * Called by otp.service.ts when a device is registered for the number.
 */
export async function postOtpAlert(uid: string, code: string, appName: string, expiresAt: number): Promise<void> {
  const expiryMin = Math.round((expiresAt - Date.now()) / 60000);
  const text =
    `🔐 Your ${appName} verification code:\n\n` +
    `  ${code.split('').join('  ')}\n\n` +  // spaced digits: 1  2  3  4  5  6
    `Valid for ${expiryMin} minute${expiryMin === 1 ? '' : 's'}. Do not share this code with anyone.`;
  await postAlert(uid, text, { alertType: 'otp', code, expiresAt });
}

/** The app calls this at sign-in to open/create the chat (same as openCalendarChat). */
export const openAlertsChat = onCall({ region: REGION }, async (request) => {
  const uid = requireSignedIn(request);
  await ensureAlertsUser();
  const { chatId, created } = await ensureAlertsChat(uid);
  if (created) {
    await postAlert(uid, WELCOME);
    log.info('alerts chat created', { uid });
  }
  return { chatId };
});
