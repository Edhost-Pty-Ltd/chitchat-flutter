// ─── Anonymous group messages ────────────────────────────────────────────────
// A member posts in a group without their name, photo or number. The message
// is written here with senderId 'anonymous' (members cannot read who sent
// it); the real sender is kept server-side only, in
// chats/{chatId}/anonSenders/{messageId} (no client access in the rules), so
// onMessageCreated can leave them out of the unread count and the push.
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { db } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { consumeRateLimit } from '../security/security.service';
import { parse, requireUid } from '../utils/validators';
import { log } from '../utils/logger';

export const ANONYMOUS = 'anonymous';

const mediaSchema = z.object({
  path: z.string().min(1).max(500),
  thumbPath: z.string().max(500).nullish(),
  fileName: z.string().max(300).nullish(),
  size: z.number().int().nonnegative().nullish(),
  mimeType: z.string().max(120).nullish(),
  durationMs: z.number().int().nonnegative().nullish(),
  width: z.number().nullish(),
  height: z.number().nullish(),
  waveform: z.array(z.number()).max(200).nullish(),
}).strict();

const schema = z.object({
  chatId: z.string().min(1).max(200),
  type: z.enum(['text', 'image', 'video', 'voice', 'file']).default('text'),
  /** The caption of a photo, video or document may be empty. */
  text: z.string().trim().max(4096).default(''),
  media: mediaSchema.nullish(),
  replyTo: z.object({
    messageId: z.string().min(1).max(200),
    senderId: z.string().max(128),
    type: z.string().max(20),
    text: z.string().max(500).nullish(),
  }).strict().nullish(),
}).strict();

export const sendAnonymousMessage = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(schema, request.data);
  if (input.type === 'text' ? input.text.length === 0 : !input.media) {
    throw new HttpsError('invalid-argument', input.type === 'text' ? 'Type a message' : 'The file is missing');
  }
  // Only files uploaded into this chat's folders.
  const inChat = (p?: string | null) => !p || p.startsWith(`chats/${input.chatId}/media/`) || p.startsWith(`chats/${input.chatId}/voice/`) || p.startsWith(`chats/${input.chatId}/thumbs/`);
  if (input.media && (!inChat(input.media.path) || !inChat(input.media.thumbPath))) {
    throw new HttpsError('invalid-argument', 'The file must be in this chat');
  }
  await consumeRateLimit(`anon:${uid}`, 60, 3600);
  const chatRef = db.collection('chats').doc(input.chatId);
  const chat = await chatRef.get();
  const members: string[] = chat.get('members') ?? [];
  if (!chat.exists || !members.includes(uid)) throw new HttpsError('permission-denied', 'You are not in this group');
  if (chat.get('type') !== 'group') throw new HttpsError('failed-precondition', 'Anonymous messages are for groups');
  const adminsOnly = chat.get('settings.onlyAdminsCanSend') === true;
  if (adminsOnly && !((chat.get('admins') as string[] | undefined) ?? []).includes(uid)) {
    throw new HttpsError('permission-denied', 'Only admins can send messages');
  }
  const ref = chatRef.collection('messages').doc();
  const batch = db.batch();
  // Who sent it first: onMessageCreated reads it as soon as the message exists.
  batch.set(chatRef.collection('anonSenders').doc(ref.id), { uid, at: FieldValue.serverTimestamp() });
  batch.set(ref, {
    senderId: ANONYMOUS,
    type: input.type,
    text: input.text.length > 0 ? input.text : null,
    ...(input.media ? { media: Object.fromEntries(Object.entries(input.media).filter(([, v]) => v !== null && v !== undefined)) } : {}),
    anonymous: true,
    ...(input.replyTo ? { replyTo: { ...input.replyTo, text: input.replyTo.text ?? null } } : {}),
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  });
  await batch.commit();
  log.info('anonymous message', { chatId: input.chatId });
  return { messageId: ref.id };
});

/** The real sender of an anonymous message (server only). */
export async function anonymousSenderOf(chatId: string, messageId: string): Promise<string | null> {
  const snap = await db.doc(`chats/${chatId}/anonSenders/${messageId}`).get();
  return (snap.get('uid') as string | undefined) ?? null;
}
