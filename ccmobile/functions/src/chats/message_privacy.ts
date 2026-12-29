// ─── Privacy > Who can message me ────────────────────────────────────────────
// Enforced where a NEW direct chat is created (createDirectChat, broadcasts,
// meeting invites). Chats that already exist keep working whatever the
// setting says, so changing it never cuts off a conversation in progress.
// The setting is the public flag users/{uid}.privacyPublic.messages.
import { HttpsError } from 'firebase-functions/v2/https';
import { db } from '../config/firebase_admin';

export type MessagePolicy = 'Everyone' | 'Contacts' | 'Nobody';

export function parseMessagePolicy(v: unknown): MessagePolicy {
  return v === 'Contacts' || v === 'Nobody' ? v : 'Everyone';
}

/** "Contacts" = they share a chat with me, or my phone book has their number. */
export function mayStartChat(policy: MessagePolicy, isContact: boolean): boolean {
  if (policy === 'Nobody') return false;
  if (policy === 'Contacts') return isContact;
  return true;
}

export const CONTACTS_ONLY_MESSAGE = 'only accepts messages from their contacts';
export const NOBODY_MESSAGE = 'is not accepting new messages';

/**
 * Is [sender] allowed to open a new direct chat with [recipient]?
 * users/{recipient}/peers/{sender}: they chatted before.
 * users/{recipient}/phoneContacts/{sender}: the recipient's phone book has the
 * sender's number (written by matchContacts when the recipient syncs contacts).
 */
export async function canStartChat(sender: string, recipient: string, recipientDoc?: FirebaseFirestore.DocumentSnapshot): Promise<{ ok: boolean; policy: MessagePolicy }> {
  const doc = recipientDoc ?? (await db.collection('users').doc(recipient).get());
  const policy = parseMessagePolicy(doc.get('privacyPublic.messages'));
  if (policy === 'Everyone') return { ok: true, policy };
  if (policy === 'Nobody') return { ok: false, policy };
  const [peer, contact] = await Promise.all([
    db.doc(`users/${recipient}/peers/${sender}`).get(),
    db.doc(`users/${recipient}/phoneContacts/${sender}`).get(),
  ]);
  return { ok: mayStartChat(policy, peer.exists || contact.exists), policy };
}

export function refusal(policy: MessagePolicy, name: string): HttpsError {
  const text = policy === 'Nobody' ? `${name} ${NOBODY_MESSAGE}` : `${name} ${CONTACTS_ONLY_MESSAGE}`;
  return new HttpsError('permission-denied', text, { code: policy === 'Nobody' ? 'MESSAGES_NOBODY' : 'MESSAGES_CONTACTS_ONLY' });
}
