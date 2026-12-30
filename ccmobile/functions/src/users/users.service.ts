// ─── Accounts, contacts and profile analytics ────────────────────────────────
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp, type DocumentReference } from 'firebase-admin/firestore';
import { z } from 'zod';
import { auth, bucket, db, rtdb } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { appVariantSchema, parse, requirePrimaryDevice, requireUid, tryNormalizePhone } from '../utils/validators';
import { consumeRateLimit } from '../security/security.service';
import { log } from '../utils/logger';

const DEFAULT_PRIVACY = {
  lastSeen: 'Contacts',
  profilePhoto: 'Contacts',
  about: 'Everyone',
  groups: 'Contacts',
  calls: 'Everyone',
  messages: 'Everyone',
  readReceipts: true,
  statusAudience: 'contacts',
  statusExcludedUsers: [] as string[],
  statusIncludedUsers: [] as string[],
  statusAllowReshare: false,
};

const addressSchema = z.object({
  street: z.string().max(200).default(''),
  city: z.string().max(100).default(''),
  province: z.string().max(100).default(''),
  postalCode: z.string().max(20).default(''),
  country: z.string().max(100).default(''),
});

const registerSchema = z.object({
  app: appVariantSchema,
  displayName: z.string().trim().min(1).max(100),
  firstName: z.string().trim().max(60).optional(),
  lastName: z.string().trim().max(60).optional(),
  about: z.string().trim().max(500).optional(),
  photoPath: z.string().max(300).optional(),
  acceptedTermsVersion: z.string().min(1).max(20),
  business: z
    .object({
      email: z.string().email().max(200).optional().or(z.literal('')),
      website: z.string().max(300).optional(),
      industry: z.string().max(100).optional(),
      address: addressSchema.optional(),
      timezone: z.string().max(64).optional(),
    })
    .optional(),
});

/** Create users/{uid} for a phone-verified sign-in that has no profile yet. */
export const completeRegistration = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);

  // Prefer the token claim; for brand-new accounts it can lag by a few seconds
  // while Firebase Auth propagates the phone number to the token cache, so fall
  // back to reading it straight from the Auth user record.
  let phone = request.auth?.token.phone_number as string | undefined;
  if (!phone) {
    try {
      const authUser = await auth.getUser(uid);
      phone = authUser.phoneNumber;
    } catch (_) {
      // If we can't read the user record the uid is bogus; requireUid already
      // guards against that, but be defensive.
    }
  }
  if (!phone) throw new HttpsError('failed-precondition', 'Your phone number could not be confirmed. Sign out and try again.');

  const input = parse(registerSchema, request.data);
  await consumeRateLimit(`register:${uid}`, 5, 3600);

  if (input.photoPath && !input.photoPath.startsWith(`avatars/${uid}/`)) {
    throw new HttpsError('invalid-argument', 'photoPath must be inside your avatar folder');
  }

  const userRef = db.collection('users').doc(uid);
  const indexRef = db.collection('phoneIndex').doc(phone);
  const membershipRef = db.collection('memberships').doc(uid);
  const created = await db.runTransaction(async (tx) => {
    const [userSnap, indexSnap, membership] = await Promise.all([tx.get(userRef), tx.get(indexRef), tx.get(membershipRef)]);
    if (userSnap.exists) return false;
    if (indexSnap.exists && indexSnap.get('uid') !== uid) {
      throw new HttpsError('already-exists', 'This number already belongs to another account');
    }
    // Someone a business added as an agent is staff, not a business of their
    // own: a personal profile, even when they register in the Business app.
    const isAgent = membership.exists && membership.get('role') === 'agent'
      && ['provisioned', 'active'].includes(membership.get('status'));
    const isBusiness = input.app === 'business' && !isAgent;
    tx.set(userRef, {
      uid,
      phoneNumber: phone,
      displayName: input.displayName,
      displayNameLower: input.displayName.toLowerCase(),
      firstName: input.firstName ?? null,
      lastName: input.lastName ?? null,
      about: input.about ?? (isBusiness ? 'Business account' : 'Hey there! I am using ChitChat'),
      photoPath: input.photoPath ?? null,
      accountType: isBusiness ? 'business' : 'personal',
      registeredApp: input.app,
      // The app this person is signed in with now (verifyOtp keeps it current).
      activeApp: input.app,
      business: isBusiness
        ? {
            name: input.displayName,
            email: input.business?.email || null,
            website: input.business?.website || null,
            industry: input.business?.industry || null,
            address: input.business?.address ?? null,
            timezone: input.business?.timezone ?? 'Africa/Johannesburg',
            workSchedule: null,
            autoResponder: { enabled: false, message: '' },
          }
        : null,
      privacyPublic: {
        lastSeen: DEFAULT_PRIVACY.lastSeen,
        profilePhoto: DEFAULT_PRIVACY.profilePhoto,
        about: DEFAULT_PRIVACY.about,
        groups: DEFAULT_PRIVACY.groups,
        calls: DEFAULT_PRIVACY.calls,
        messages: DEFAULT_PRIVACY.messages,
        readReceipts: DEFAULT_PRIVACY.readReceipts,
      },
      identityVerified: true,
      acceptedTermsVersion: input.acceptedTermsVersion,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.set(userRef.collection('private').doc('settings'), {
      privacy: DEFAULT_PRIVACY,
      notifications: { messages: true, groups: true, calls: true, statusReactions: true, showPreview: true },
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.set(userRef.collection('stats').doc('counters'), {
      messagesSent: 0,
      messagesDelivered: 0,
      messagesRead: 0,
      profileViews: 0,
      profileViewsToday: 0,
      profileViewsDay: '',
    });
    tx.set(indexRef, { uid, updatedAt: FieldValue.serverTimestamp() });
    return true;
  });
  log.info('Registration', { uid, created, app: input.app });
  return { created };
});

const matchSchema = z.object({ phones: z.array(z.string().max(32)).min(1).max(1000) });

/**
 * Which of these phone numbers have accounts? The client sends numbers from
 * its own phone book. Results respect the target's profilePhoto privacy and
 * never include blocked-either-way pairs. Rate limited so it cannot be used to
 * enumerate the user base.
 */
export const matchContacts = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(matchSchema, request.data);
  await consumeRateLimit(`match:${uid}`, 30, 3600);

  // phone_number may lag for brand-new accounts; fall back to the user record.
  const own = (request.auth?.token.phone_number as string | undefined)
    ?? (await auth.getUser(uid).then((u) => u.phoneNumber).catch(() => undefined));
  const region = own ? undefined : 'ZA';
  const unique = [...new Set(input.phones.map((p) => tryNormalizePhone(p, region ?? 'ZA')).filter((p): p is string => !!p))]
    .filter((p) => p !== own);
  if (unique.length === 0) return { matches: [] };

  const indexRefs = unique.map((p) => db.collection('phoneIndex').doc(p));
  const indexSnaps = await db.getAll(...indexRefs);
  const uids = indexSnaps.filter((s) => s.exists).map((s) => s.get('uid') as string);
  if (uids.length === 0) return { matches: [] };

  const userSnaps = await db.getAll(...uids.map((id) => db.collection('users').doc(id)));
  const blockedByMe = await db.getAll(...uids.map((id) => db.doc(`users/${uid}/blocked/${id}`)));
  const blockedMe = await db.getAll(...uids.map((id) => db.doc(`users/${id}/blocked/${uid}`)));
  // "My contacts" for Privacy > Who can message me: the caller's phone book has
  // these people, so they may start a chat with the caller. Numbers only, never names.
  const writer = db.bulkWriter();
  for (const id of uids) {
    if (id !== uid) void writer.set(db.doc(`users/${uid}/phoneContacts/${id}`), { at: FieldValue.serverTimestamp() }, { merge: true });
  }
  await writer.close().catch((err) => log.warn('phoneContacts write failed', { err: String(err) }));
  const matches = userSnaps
    .map((snap, i) => ({ snap, i }))
    .filter(({ snap, i }) => snap.exists && !blockedMe[i].exists)
    .map(({ snap, i }) => {
      const data = snap.data()!;
      const photoVisible = data.privacyPublic?.profilePhoto === 'Everyone';
      return {
        uid: snap.id,
        phoneNumber: data.phoneNumber,
        displayName: data.displayName ?? null,
        about: data.privacyPublic?.about === 'Nobody' ? null : data.about ?? null,
        photoPath: photoVisible ? data.photoPath ?? null : null,
        accountType: data.accountType ?? 'personal',
        iBlocked: blockedByMe[i].exists,
      };
    });
  return { matches };
});

const viewSchema = z.object({ viewedUid: z.string().min(1).max(128) });

/** Count a profile view for the Business analytics dashboard (one per viewer per day). */
export const recordProfileView = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { viewedUid } = parse(viewSchema, request.data);
  if (viewedUid === uid) return { counted: false };
  const day = new Date().toISOString().slice(0, 10);
  const marker = db.doc(`users/${viewedUid}/profileViews/${day}_${uid}`);
  const counters = db.doc(`users/${viewedUid}/stats/counters`);
  const counted = await db.runTransaction(async (tx) => {
    const [m, c] = await Promise.all([tx.get(marker), tx.get(counters)]);
    if (m.exists) return false;
    tx.set(marker, { viewerUid: uid, at: FieldValue.serverTimestamp(), expiresAt: Timestamp.fromMillis(Date.now() + 90 * 864e5) });
    const sameDay = c.get('profileViewsDay') === day;
    tx.set(
      counters,
      {
        profileViews: FieldValue.increment(1),
        profileViewsToday: sameDay ? FieldValue.increment(1) : 1,
        profileViewsDay: day,
        profileViewsUpdatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    return true;
  });
  return { counted };
});

async function deleteCollection(ref: FirebaseFirestore.CollectionReference): Promise<void> {
  // recursiveDelete handles subcollections and batching.
  await db.recursiveDelete(ref);
}

/** Permanently delete the caller's account and data (mirrors DELETE /me). */
export const deleteAccount = onCall({ region: REGION, timeoutSeconds: 300 }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const userRef = db.collection('users').doc(uid);
  const user = await userRef.get();
  const phone = user.get('phoneNumber') as string | undefined;

  // 1. Leave every chat: groups lose the member, direct chats keep the other side's copy.
  const chats = await db.collection('chats').where('members', 'array-contains', uid).get();
  for (const chat of chats.docs) {
    const data = chat.data();
    if (data.type === 'group') {
      const admins: string[] = (data.admins ?? []).filter((a: string) => a !== uid);
      const members: string[] = (data.members ?? []).filter((m: string) => m !== uid);
      if (members.length === 0) {
        await db.recursiveDelete(chat.ref);
        continue;
      }
      if (admins.length === 0) admins.push(members[0]);
      await chat.ref.update({ members, admins, updatedAt: FieldValue.serverTimestamp() });
      await chat.ref.collection('messages').add(systemMessage(`A participant deleted their account`));
    } else {
      await chat.ref.update({ deletedMembers: FieldValue.arrayUnion(uid) });
    }
  }

  // 2. Own statuses.
  const statuses = await db.collection('statuses').where('ownerId', '==', uid).get();
  await Promise.all(statuses.docs.map((s) => db.recursiveDelete(s.ref)));

  // 3. Profile and every subcollection (inbox, devices, blocked, history, catalog...).
  await deleteCollection(userRef.collection('inbox'));
  await db.recursiveDelete(userRef);
  if (phone) await db.collection('phoneIndex').doc(phone).delete();

  // 4. Presence and media.
  await Promise.all(['presence', 'lastSeen', 'activeChat', 'presenceAccess'].map((p) =>
    rtdb().ref(`${p}/${uid}`).remove().catch(() => undefined)));
  for (const prefix of [`avatars/${uid}/`, `statuses/${uid}/`, `catalog/${uid}/`]) {
    await bucket().deleteFiles({ prefix }).catch((err) => log.warn('media delete failed', { prefix, err: String(err) }));
  }

  // 5. Audit row (no personal data) and the Auth user.
  await db.collection('accountDeletionLogs').add({ uid, reason: 'user_requested', deletedAt: FieldValue.serverTimestamp() });
  await auth.deleteUser(uid).catch((err) => log.warn('auth delete failed', { uid, err: String(err) }));
  log.info('Account deleted', { uid });
  return { ok: true };
});

export function systemMessage(text: string, extra: Record<string, unknown> = {}) {
  return {
    senderId: 'system',
    type: 'system',
    text,
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
    ...extra,
  };
}

export type DocRef = DocumentReference;
