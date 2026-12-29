// ─── Chats and groups ────────────────────────────────────────────────────────
// chats/{chatId} is written only here; members read it. Every member also has
// an inbox row users/{uid}/inbox/{chatId}, which the chat list listens to.
import { randomBytes } from 'node:crypto';
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { db } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { parse, requireUid } from '../utils/validators';
import { systemMessage } from '../users/users.service';
import { disappearLabel, isDisappearChoice } from '../messages/disappearing';
import { canStartChat, refusal } from './message_privacy';

export const MAX_GROUP_MEMBERS = 512;

export function directChatId(a: string, b: string): string {
  return `d_${[a, b].sort().join('_')}`;
}

/**
 * Record that people share a chat ("contacts" in the privacy rules): writes
 * users/{a}/peers/{b} for every pair that includes someone in `focus` (all
 * pairs when focus is omitted). Runs after the chat commit with a BulkWriter,
 * so large groups never hit the 500-writes-per-batch limit.
 */
export async function writePeers(uids: string[], chatId: string, focus?: string[]): Promise<void> {
  const writer = db.bulkWriter();
  const centre = new Set(focus ?? uids);
  let pairs = 0;
  for (const a of uids) {
    for (const b of uids) {
      if (a === b || (!centre.has(a) && !centre.has(b))) continue;
      if (++pairs > 50_000) break;
      void writer.set(db.doc(`users/${a}/peers/${b}`), { since: FieldValue.serverTimestamp(), lastChatId: chatId }, { merge: true });
    }
  }
  await writer.close();
}

async function displayName(uid: string): Promise<string> {
  const snap = await db.collection('users').doc(uid).get();
  return (snap.get('displayName') as string | undefined) ?? 'Someone';
}

/** The timer a person picked in Settings > Privacy for their new chats (0 = off). */
async function defaultDisappearSec(uid: string): Promise<number> {
  const snap = await db.doc(`users/${uid}/private/settings`).get();
  const sec = snap.get('privacy.defaultDisappearSec');
  return isDisappearChoice(sec) ? sec : 0;
}
/** Members who may be added by `actor`, honouring each target's "groups" privacy. */
async function filterAddable(actor: string, targets: string[]): Promise<{ allowed: string[]; refused: string[] }> {
  const unique = [...new Set(targets)].filter((t) => t !== actor);
  if (unique.length === 0) return { allowed: [], refused: [] };
  const users = await db.getAll(...unique.map((u) => db.collection('users').doc(u)));
  const peers = await db.getAll(...unique.map((u) => db.doc(`users/${u}/peers/${actor}`)));
  const blocks = await db.getAll(...unique.map((u) => db.doc(`users/${u}/blocked/${actor}`)));
  const allowed: string[] = [];
  const refused: string[] = [];
  unique.forEach((uid, i) => {
    const setting = users[i].get('privacyPublic.groups') ?? 'Contacts';
    const ok =
      users[i].exists &&
      !blocks[i].exists &&
      setting !== 'Nobody' &&
      !(setting === 'Contacts' && !peers[i].exists);
    (ok ? allowed : refused).push(uid);
  });
  return { allowed, refused };
}

/**
 * The direct chat between [a] and [b], created if missing (both inbox rows;
 * [b]'s stays hidden until a message arrives). Callers check privacy.
 */
export async function ensureDirectChat(a: string, b: string): Promise<string> {
  const chatId = directChatId(a, b);
  const chatRef = db.collection('chats').doc(chatId);
  const created = await db.runTransaction(async (tx) => {
    if ((await tx.get(chatRef)).exists) return false;
    tx.set(chatRef, {
      type: 'direct', members: [a, b].sort(), admins: [], createdBy: a,
      createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), lastMessage: null,
    });
    for (const [me, them] of [[a, b], [b, a]]) {
      tx.set(db.doc(`users/${me}/inbox/${chatId}`), {
        chatId, type: 'direct', otherUid: them, title: null, photoPath: null, lastMessage: null,
        unreadCount: 0, pinned: false, archived: false, hidden: me !== a, mutedUntil: null, clearedAt: null,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    return true;
  });
  if (created) await writePeers([a, b], chatId);
  return chatId;
}

/**
 * The chat with myself ("Name (You)", WhatsApp): notes, and the meeting
 * reminders ChitChat Calendar posts there. Its only member is [uid].
 */
export async function ensureSelfChat(uid: string): Promise<string> {
  const chatId = directChatId(uid, uid);
  const chatRef = db.collection('chats').doc(chatId);
  await db.runTransaction(async (tx) => {
    if ((await tx.get(chatRef)).exists) return;
    tx.set(chatRef, {
      type: 'direct', self: true, members: [uid], admins: [], createdBy: uid,
      createdAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(), lastMessage: null,
    });
    tx.set(db.doc(`users/${uid}/inbox/${chatId}`), {
      chatId, type: 'direct', otherUid: uid, title: null, photoPath: null, lastMessage: null,
      unreadCount: 0, pinned: false, archived: false, hidden: false, mutedUntil: null, clearedAt: null,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return chatId;
}

const directSchema = z.object({ otherUid: z.string().min(1).max(128) });

export const createDirectChat = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { otherUid } = parse(directSchema, request.data);
  if (otherUid === uid) throw new HttpsError('invalid-argument', 'You cannot chat with yourself');
  const other = await db.collection('users').doc(otherUid).get();
  if (!other.exists) throw new HttpsError('not-found', 'This person is not on ChitChat');

  const chatId = directChatId(uid, otherUid);
  const chatRef = db.collection('chats').doc(chatId);
  // Privacy > Who can message me: only a NEW chat is refused; existing ones keep working.
  if (!(await chatRef.get()).exists) {
    const verdict = await canStartChat(uid, otherUid, other);
    if (!verdict.ok) throw refusal(verdict.policy, (other.get('displayName') as string | undefined) ?? 'This person');
  }
  const disappearAfterSec = await defaultDisappearSec(uid);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(chatRef);
    if (snap.exists) {
      // Un-hide for the caller if they deleted it earlier; keep the history cutoff.
      tx.set(db.doc(`users/${uid}/inbox/${chatId}`), { hidden: false }, { merge: true });
      return;
    }
    tx.set(chatRef, {
      type: 'direct',
      members: [uid, otherUid].sort(),
      admins: [],
      createdBy: uid,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      lastMessage: null,
      ...(disappearAfterSec > 0 ? { disappearAfterSec } : {}),
    });
    for (const [me, them] of [[uid, otherUid], [otherUid, uid]]) {
      tx.set(db.doc(`users/${me}/inbox/${chatId}`), {
        chatId,
        type: 'direct',
        otherUid: them,
        title: null,
        photoPath: null,
        lastMessage: null,
        unreadCount: 0,
        pinned: false,
        archived: false,
        hidden: me !== uid, // the other person sees it once a message arrives
        mutedUntil: null,
        clearedAt: null,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  });
  await writePeers([uid, otherUid], chatId);
  return { chatId };
});

const groupSchema = z.object({
  name: z.string().trim().min(1).max(100),
  members: z.array(z.string().min(1).max(128)).min(1).max(MAX_GROUP_MEMBERS - 1),
  photoPath: z.string().max(300).optional(),
  description: z.string().max(500).optional(),
});

export const createGroup = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(groupSchema, request.data);
  const { allowed, refused } = await filterAddable(uid, input.members);
  if (allowed.length === 0) throw new HttpsError('failed-precondition', 'None of these people can be added to groups by you');
  const chatRef = db.collection('chats').doc();
  if (input.photoPath && !input.photoPath.startsWith(`groups/${chatRef.id}/`) && !input.photoPath.startsWith(`avatars/${uid}/`)) {
    throw new HttpsError('invalid-argument', 'Invalid group photo path');
  }
  const members = [uid, ...allowed];
  const creatorName = await displayName(uid);
  const disappearAfterSec = await defaultDisappearSec(uid);
  const batch = db.batch();
  batch.set(chatRef, {
    type: 'group',
    groupName: input.name,
    groupPhotoPath: input.photoPath ?? null,
    description: input.description ?? '',
    members,
    admins: [uid],
    createdBy: uid,
    createdAt: FieldValue.serverTimestamp(),
    updatedAt: FieldValue.serverTimestamp(),
    lastMessage: null,
    settings: { onlyAdminsCanSend: false, onlyAdminsCanEditInfo: true },
    ...(disappearAfterSec > 0 ? { disappearAfterSec } : {}),
  });
  const inboxRow = {
    chatId: chatRef.id,
    type: 'group',
    otherUid: null,
    title: input.name,
    photoPath: input.photoPath ?? null,
    lastMessage: null,
    unreadCount: 0,
    pinned: false,
    archived: false,
    hidden: false,
    mutedUntil: null,
    clearedAt: null,
  };
  batch.set(chatRef.collection('messages').doc(), systemMessage(`${creatorName} created the group "${input.name}"`, { subtype: 'group_created' }));
  if (disappearAfterSec > 0) {
    batch.set(chatRef.collection('messages').doc(), systemMessage(
      `${creatorName} turned on disappearing messages: ${disappearLabel(disappearAfterSec)}`,
      { subtype: 'disappearing', disappearAfterSec },
    ));
  }
  await batch.commit();
  const inboxWriter = db.bulkWriter();
  for (const member of members) {
    void inboxWriter.set(db.doc(`users/${member}/inbox/${chatRef.id}`), { ...inboxRow, updatedAt: FieldValue.serverTimestamp() });
  }
  await inboxWriter.close();
  await writePeers(members, chatRef.id);
  return { chatId: chatRef.id, refused };
});

async function loadGroup(chatId: string) {
  const snap = await db.collection('chats').doc(chatId).get();
  if (!snap.exists || snap.get('type') !== 'group') throw new HttpsError('not-found', 'Group not found');
  return snap;
}

function assertAdmin(group: FirebaseFirestore.DocumentSnapshot, uid: string): void {
  if (!(group.get('admins') as string[]).includes(uid)) throw new HttpsError('permission-denied', 'Only group admins can do this');
}

const updateGroupSchema = z.object({
  chatId: z.string().min(1).max(128),
  name: z.string().trim().min(1).max(100).optional(),
  description: z.string().max(500).optional(),
  photoPath: z.string().max(300).nullable().optional(),
  addMembers: z.array(z.string()).max(100).optional(),
  removeMembers: z.array(z.string()).max(100).optional(),
  settings: z.object({ onlyAdminsCanSend: z.boolean().optional(), onlyAdminsCanEditInfo: z.boolean().optional() }).optional(),
});

export const updateGroup = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(updateGroupSchema, request.data);
  const group = await loadGroup(input.chatId);
  const members: string[] = group.get('members');
  if (!members.includes(uid)) throw new HttpsError('permission-denied', 'Not a member of this group');
  const editingInfo = input.name !== undefined || input.description !== undefined || input.photoPath !== undefined;
  const editingMembers = !!input.addMembers?.length || !!input.removeMembers?.length || !!input.settings;
  const onlyAdminsEdit = group.get('settings.onlyAdminsCanEditInfo') !== false;
  if (editingMembers || (editingInfo && onlyAdminsEdit)) assertAdmin(group, uid);
  if (input.photoPath && !input.photoPath.startsWith(`groups/${input.chatId}/`)) {
    throw new HttpsError('invalid-argument', 'Invalid group photo path');
  }

  const actorName = await displayName(uid);
  const chatRef = group.ref;
  const batch = db.batch();
  const patch: Record<string, unknown> = { updatedAt: FieldValue.serverTimestamp() };
  const notices: string[] = [];
  if (input.name !== undefined) { patch.groupName = input.name; notices.push(`${actorName} changed the group name to "${input.name}"`); }
  if (input.description !== undefined) { patch.description = input.description; notices.push(`${actorName} changed the group description`); }
  if (input.photoPath !== undefined) { patch.groupPhotoPath = input.photoPath; notices.push(`${actorName} changed the group photo`); }
  if (input.settings) {
    for (const [k, v] of Object.entries(input.settings)) if (v !== undefined) patch[`settings.${k}`] = v;
  }

  let nextMembers = [...members];
  let refused: string[] = [];
  let addedMembers: string[] = [];
  if (input.addMembers?.length) {
    const result = await filterAddable(uid, input.addMembers.filter((m) => !members.includes(m)));
    refused = result.refused;
    if (nextMembers.length + result.allowed.length > MAX_GROUP_MEMBERS) throw new HttpsError('out-of-range', 'Group is full');
    nextMembers = [...nextMembers, ...result.allowed];
    for (const added of result.allowed) {
      batch.set(db.doc(`users/${added}/inbox/${input.chatId}`), {
        chatId: input.chatId, type: 'group', otherUid: null,
        title: input.name ?? group.get('groupName'), photoPath: input.photoPath ?? group.get('groupPhotoPath') ?? null,
        lastMessage: group.get('lastMessage') ?? null, unreadCount: 0, pinned: false, archived: false, hidden: false,
        mutedUntil: null, clearedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
      });
      batch.delete(chatRef.collection('pastMembers').doc(added));
      notices.push(`${actorName} added ${await displayName(added)}`);
    }
    addedMembers = result.allowed;
  }
  if (input.removeMembers?.length) {
    for (const removed of input.removeMembers) {
      if (removed === uid || !nextMembers.includes(removed)) continue;
      nextMembers = nextMembers.filter((m) => m !== removed);
      const name = await displayName(removed);
      batch.set(chatRef.collection('pastMembers').doc(removed), { displayName: name, leftAt: FieldValue.serverTimestamp(), removedBy: uid });
      batch.set(db.doc(`users/${removed}/inbox/${input.chatId}`), { removed: true, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
      notices.push(`${actorName} removed ${name}`);
    }
  }
  if (nextMembers !== members) {
    patch.members = nextMembers;
    patch.admins = (group.get('admins') as string[]).filter((a) => nextMembers.includes(a));
  }
  batch.update(chatRef, patch);
  for (const text of notices) batch.set(chatRef.collection('messages').doc(), systemMessage(text));
  await batch.commit();
  // Keep every member's inbox title/photo in sync (BulkWriter: groups can exceed a batch).
  if (input.name !== undefined || input.photoPath !== undefined) {
    const writer = db.bulkWriter();
    for (const m of nextMembers) {
      void writer.set(db.doc(`users/${m}/inbox/${input.chatId}`), {
        ...(input.name !== undefined ? { title: input.name } : {}),
        ...(input.photoPath !== undefined ? { photoPath: input.photoPath } : {}),
      }, { merge: true });
    }
    await writer.close();
  }
  if (addedMembers.length) await writePeers(nextMembers, input.chatId, addedMembers);
  return { ok: true, refused };
});

const roleSchema = z.object({ chatId: z.string(), userId: z.string(), role: z.enum(['admin', 'member']) });

export const setMemberRole = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(roleSchema, request.data);
  await db.runTransaction(async (tx) => {
    const ref = db.collection('chats').doc(input.chatId);
    const group = await tx.get(ref);
    if (!group.exists || group.get('type') !== 'group') throw new HttpsError('not-found', 'Group not found');
    assertAdmin(group, uid);
    const members: string[] = group.get('members');
    if (!members.includes(input.userId)) throw new HttpsError('not-found', 'Not a member');
    let admins: string[] = group.get('admins');
    if (input.role === 'admin') admins = [...new Set([...admins, input.userId])];
    else {
      admins = admins.filter((a) => a !== input.userId);
      if (admins.length === 0) throw new HttpsError('failed-precondition', 'A group needs at least one admin');
    }
    tx.update(ref, { admins, updatedAt: FieldValue.serverTimestamp() });
  });
  return { ok: true };
});

const chatIdSchema = z.object({ chatId: z.string().min(1).max(128) });

export const leaveGroup = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { chatId } = parse(chatIdSchema, request.data);
  const name = await displayName(uid);
  await db.runTransaction(async (tx) => {
    const ref = db.collection('chats').doc(chatId);
    const group = await tx.get(ref);
    if (!group.exists || group.get('type') !== 'group') throw new HttpsError('not-found', 'Group not found');
    const members: string[] = (group.get('members') as string[]).filter((m) => m !== uid);
    if (members.length === (group.get('members') as string[]).length) throw new HttpsError('permission-denied', 'Not a member');
    let admins: string[] = (group.get('admins') as string[]).filter((a) => a !== uid);
    // Last admin leaving: promote the longest-standing remaining member (RN rule).
    if (admins.length === 0 && members.length > 0) admins = [members[0]];
    tx.update(ref, { members, admins, updatedAt: FieldValue.serverTimestamp() });
    tx.set(ref.collection('pastMembers').doc(uid), { displayName: name, leftAt: FieldValue.serverTimestamp() });
    tx.set(db.doc(`users/${uid}/inbox/${chatId}`), { removed: true, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    tx.set(ref.collection('messages').doc(), systemMessage(`${name} left`));
  });
  return { ok: true };
});

function newInviteCode(): string {
  return randomBytes(9).toString('base64url');
}

/** Any member may read the code; admins may reset it. */
export const getInviteCode = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { chatId } = parse(chatIdSchema, request.data);
  const group = await loadGroup(chatId);
  if (!(group.get('members') as string[]).includes(uid)) throw new HttpsError('permission-denied', 'Not a member');
  const existing = await db.collection('chatInvites').where('chatId', '==', chatId).limit(1).get();
  if (!existing.empty) return { inviteCode: existing.docs[0].id };
  const code = newInviteCode();
  await db.collection('chatInvites').doc(code).set({ chatId, createdBy: uid, createdAt: FieldValue.serverTimestamp() });
  return { inviteCode: code };
});

export const resetInviteCode = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { chatId } = parse(chatIdSchema, request.data);
  const group = await loadGroup(chatId);
  assertAdmin(group, uid);
  const existing = await db.collection('chatInvites').where('chatId', '==', chatId).get();
  const batch = db.batch();
  existing.docs.forEach((d) => batch.delete(d.ref));
  const code = newInviteCode();
  batch.set(db.collection('chatInvites').doc(code), { chatId, createdBy: uid, createdAt: FieldValue.serverTimestamp() });
  await batch.commit();
  return { inviteCode: code };
});

const codeSchema = z.object({ code: z.string().min(6).max(64).regex(/^[A-Za-z0-9_\-]+$/) });

export const previewInvite = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { code } = parse(codeSchema, request.data);
  const invite = await db.collection('chatInvites').doc(code).get();
  if (!invite.exists) throw new HttpsError('not-found', 'This invite link is invalid or was reset');
  const group = await loadGroup(invite.get('chatId'));
  const members: string[] = group.get('members');
  const admins: string[] = group.get('admins') ?? [];
  // Who is in it (the app shows the ones in my contacts first, with the
  // names I saved). The photo follows each person's profile-photo privacy.
  const shown = members.slice(0, 100);
  const snaps = shown.length === 0 ? [] : await db.getAll(...shown.map((m) => db.collection('users').doc(m)));
  const people = snaps
    .filter((s) => s.exists)
    .map((s) => ({
      uid: s.id,
      name: (s.get('displayName') as string | undefined)?.trim() || null,
      photoPath: s.get('privacyPublic.profilePhoto') === 'Nobody' ? null : ((s.get('photoPath') as string | undefined) ?? null),
      admin: admins.includes(s.id),
    }));
  return {
    chatId: group.id,
    name: group.get('groupName'),
    description: group.get('description') ?? '',
    photoPath: group.get('groupPhotoPath') ?? null,
    memberCount: members.length,
    alreadyMember: members.includes(uid),
    members: people,
  };
});

export const joinByInvite = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { code } = parse(codeSchema, request.data);
  const invite = await db.collection('chatInvites').doc(code).get();
  if (!invite.exists) throw new HttpsError('not-found', 'This invite link is invalid or was reset');
  const chatId = invite.get('chatId') as string;
  const name = await displayName(uid);
  const alreadyMember = await db.runTransaction(async (tx) => {
    const ref = db.collection('chats').doc(chatId);
    const group = await tx.get(ref);
    if (!group.exists) throw new HttpsError('not-found', 'Group not found');
    const members: string[] = group.get('members');
    if (members.includes(uid)) return true;
    if (members.length >= MAX_GROUP_MEMBERS) throw new HttpsError('out-of-range', 'Group is full');
    const next = [...members, uid];
    tx.update(ref, { members: next, updatedAt: FieldValue.serverTimestamp() });
    tx.set(db.doc(`users/${uid}/inbox/${chatId}`), {
      chatId, type: 'group', otherUid: null, title: group.get('groupName'), photoPath: group.get('groupPhotoPath') ?? null,
      lastMessage: group.get('lastMessage') ?? null, unreadCount: 0, pinned: false, archived: false, hidden: false,
      mutedUntil: null, clearedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    });
    tx.set(ref.collection('messages').doc(), systemMessage(`${name} joined using an invite link`));
    return false;
  });
  if (!alreadyMember) {
    const members = (await db.collection('chats').doc(chatId).get()).get('members') as string[];
    await writePeers(members, chatId, [uid]);
  }
  return { chatId, alreadyMember };
});

const timerSchema = z.object({
  chatId: z.string().min(1).max(128),
  seconds: z.number().int().refine(isDisappearChoice, 'Choose off, 1 hour, 6 hours or 24 hours'),
});
/**
 * Set the disappearing-messages timer of a chat. Anyone in a direct chat may;
 * in a group only admins (like WhatsApp). New messages get `expiresAt` from
 * it (onMessageCreated); older messages keep theirs.
 */
export const setDisappearingTimer = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { chatId, seconds } = parse(timerSchema, request.data);
  const name = await displayName(uid);
  const changed = await db.runTransaction(async (tx) => {
    const ref = db.collection('chats').doc(chatId);
    const chat = await tx.get(ref);
    if (!chat.exists || !((chat.get('members') as string[]) ?? []).includes(uid)) throw new HttpsError('permission-denied', 'Not a member of this chat');
    if (chat.get('type') === 'group') assertAdmin(chat, uid);
    const current = isDisappearChoice(chat.get('disappearAfterSec')) ? (chat.get('disappearAfterSec') as number) : 0;
    if (current === seconds) return false;
    tx.update(ref, { disappearAfterSec: seconds, updatedAt: FieldValue.serverTimestamp() });
    tx.set(ref.collection('messages').doc(), systemMessage(
      seconds === 0 ? `${name} turned off disappearing messages` : `${name} turned on disappearing messages: ${disappearLabel(seconds)}`,
      { subtype: 'disappearing', disappearAfterSec: seconds },
    ));
    return true;
  });
  return { ok: true, changed, seconds };
});
