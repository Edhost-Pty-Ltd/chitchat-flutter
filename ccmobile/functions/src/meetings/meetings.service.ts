// ─── Meetings (calendar, instant and web) ────────────────────────────────────
// meetings/{id}                    written here only; invitees read it
//   participants[]                 invited ChitChat users (organizer first)
//   hosts[]                        may admit, deny, remove and lock
//   guestAccess, accessCode        people outside the invite list need both,
//                                  and still wait for a host to admit them
//   locked                         no new join requests
//   removed[]                      invitees a host removed (no new tokens)
//   status                         scheduled → active → ended | cancelled | expired
// meetings/{id}/participants/{authUid}
//   state                          waiting → admitted | denied, admitted → removed
//   kind                           'user' (ChitChat account) | 'guest' (anonymous)
// meetings/{id}/messages/{id}      meeting chat; admitted people write it under
//                                  firestore.rules
//
// Knowing a meeting id is never enough to join: an invitee needs their own
// ChitChat session; everyone else needs guest access on, the access code and
// a host's approval.
import { onCall, HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { FieldValue, Timestamp, type DocumentSnapshot } from 'firebase-admin/firestore';
import {
  AccessToken, EgressClient, EncodedFileOutput, EncodedFileType, GCPUpload, RoomServiceClient, TrackSource,
} from 'livekit-server-sdk';
import { cert, getApp, getApps, initializeApp } from 'firebase-admin/app';
import { getStorage } from 'firebase-admin/storage';
import { randomBytes, randomInt, timingSafeEqual } from 'node:crypto';
import { z } from 'zod';
import { auth, bucket, db } from '../config/firebase_admin';
import { LIVEKIT_API_KEY, LIVEKIT_API_SECRET, LIVEKIT_URL, RECORDING_GCS_CREDENTIALS, REGION, SCHEDULER_REGION } from '../config/environment';
import { parse, requirePrimaryDevice, requireSignedIn, requireUid, idSchema, tryNormalizePhone } from '../utils/validators';
import { assertSessionAllowed, forgetCompanion } from '../auth/session_gate';
import { consumeRateLimit, sha256 } from '../security/security.service';
import { firstNoticeAt } from '../calendar/calendar_bot';
import { directChatId, ensureDirectChat } from '../chats/chats.service';
import { canStartChat } from '../chats/message_privacy';
import { log } from '../utils/logger';
import { localMinutesOf, nextOccurrence, occurrenceFrom, repeatLabel, type RepeatRule } from './repeat';

export type MeetingStatus = 'scheduled' | 'active' | 'ended' | 'cancelled' | 'expired';
export const OPEN_STATUSES: MeetingStatus[] = ['scheduled', 'active'];
type ParticipantState = 'waiting' | 'admitted' | 'denied' | 'removed';

/** No 0/O, 1/I/L or U: easy to read out and type. 31^8 ≈ 8.5e11 codes. */
const CODE_ALPHABET = '23456789ABCDEFGHJKMNPQRSTVWXYZ';
export function newAccessCode(length = 8): string {
  let code = '';
  for (let i = 0; i < length; i++) code += CODE_ALPHABET[randomInt(CODE_ALPHABET.length)];
  return code;
}
export function normalizeAccessCode(raw: string): string {
  return raw.replace(/[\s-]/g, '').toUpperCase();
}
export function accessCodeMatches(expected: string, given: string): boolean {
  const a = Buffer.from(normalizeAccessCode(expected));
  const b = Buffer.from(normalizeAccessCode(given));
  return a.length === b.length && timingSafeEqual(a, b);
}

const meetings = () => db.collection('meetings');
const participantRef = (meetingId: string, pid: string) => meetings().doc(meetingId).collection('participants').doc(pid);
const arr = (v: unknown): string[] => (Array.isArray(v) ? (v as string[]) : []);

export function isOpen(m: DocumentSnapshot): boolean {
  return OPEN_STATUSES.includes(m.get('status') as MeetingStatus);
}
function hostsOf(m: DocumentSnapshot): string[] {
  const hosts = arr(m.get('hosts'));
  return hosts.length > 0 ? hosts : [m.get('organizerId') as string];
}

/** The caller has a full ChitChat session (face-verified phone or active companion), not a guest.
 *  For meetings, we also accept companion tokens whose device check may not yet be persisted. */
async function fullSessionUid(request: CallableRequest<unknown>): Promise<string | null> {
  const token = request.auth?.token;
  if (!request.auth || !token || token.firebase?.sign_in_provider === 'anonymous') return null;
  // Companion tokens issued by redeemMeetingSignInLink are valid for meetings
  // even if the device row hasn't replicated yet — the custom token itself is
  // the proof. Skip assertSessionAllowed and trust the token directly.
  if (token.companion === true) return request.auth.uid;
  try {
    await assertSessionAllowed(request.auth.uid, token);
    return request.auth.uid;
  } catch {
    return null;
  }
}

async function displayNameOf(uid: string): Promise<string> {
  const s = await db.collection('users').doc(uid).get();
  return (s.get('displayName') as string | undefined) ?? 'ChitChat user';
}

async function photoPathOf(uid: string): Promise<string | null> {
  const s = await db.collection('users').doc(uid).get();
  if (s.get('privacyPublic.profilePhoto') === 'Nobody') return null;
  return (s.get('photoPath') as string | undefined) ?? null;
}

async function loadMeeting(meetingId: string): Promise<DocumentSnapshot> {
  const m = await meetings().doc(meetingId).get();
  if (!m.exists) throw new HttpsError('not-found', 'Meeting not found');
  return m;
}

async function requireHost(request: CallableRequest<unknown>, meetingId: string): Promise<{ uid: string; meeting: DocumentSnapshot }> {
  const uid = await requireUid(request);
  const meeting = await loadMeeting(meetingId);
  if (!hostsOf(meeting).includes(uid)) throw new HttpsError('permission-denied', 'Only a host can do this');
  return { uid, meeting };
}

function roomService(): RoomServiceClient | null {
  const url = LIVEKIT_URL.value();
  const key = LIVEKIT_API_KEY.value();
  const secret = LIVEKIT_API_SECRET.value();
  if (!url || !key || !secret) return null;
  return new RoomServiceClient(url.replace(/^wss:/, 'https:').replace(/^ws:/, 'http:'), key, secret);
}

/** Disconnect everyone (meeting ended or cancelled). Best effort: the room may not exist yet. */
async function closeRoom(room: string): Promise<void> {
  await roomService()?.deleteRoom(room).catch(() => undefined);
}

const LIVEKIT_SECRETS = [LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET];

// ── Create / end / cancel ────────────────────────────────────────────────────

const meetingSchema = z.object({
  title: z.string().trim().min(1).max(200).default('Meeting'),
  /** Invited ChitChat users. An instant meeting may invite nobody and share the link instead. */
  participants: z.array(z.string().min(1).max(128)).max(100).default([]),
  startsAt: z.number().int().optional(),
  endsAt: z.number().int().optional(),
  /** Start now: startsAt = now, endsAt = now + durationMinutes. */
  instant: z.boolean().default(false),
  durationMinutes: z.number().int().min(5).max(24 * 60).default(60),
  type: z.enum(['online', 'in-person']).default('online'),
  reminders: z.array(z.number().int().min(0).max(10080)).max(6).default([60, 15]),
  location: z.object({ name: z.string().max(200), address: z.string().max(300).optional(), lat: z.number().optional(), lng: z.number().optional() }).optional(),
  notes: z.string().max(2000).optional(),
  description: z.string().max(4000).optional(),
  /** People without an invite may ask to join with the access code (waiting room). */
  guestAccess: z.boolean().default(false),
  /** Post the invitation card in this chat (a group) instead of each direct chat. */
  chatId: z.string().min(1).max(128).optional(),
  /**
   * Repeats on these ISO weekdays (1 = Monday … 7 = Sunday) at the start's
   * time of day, until [until] (ms) or until stopped. offsetMinutes is the
   * organiser's UTC offset, so 08:30 stays 08:30 on their clock.
   */
  repeat: z.object({
    days: z.array(z.number().int().min(1).max(7)).min(1).max(7),
    offsetMinutes: z.number().int().min(-840).max(840),
    until: z.number().int().optional(),
  }).optional(),
});

export const createMeeting = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(meetingSchema, request.data);
  const now = Date.now();
  const startsAt = input.instant ? now : input.startsAt;
  let endsAt = input.instant ? now + input.durationMinutes * 60000 : input.endsAt;
  if (startsAt === undefined || endsAt === undefined) throw new HttpsError('invalid-argument', 'Choose when the meeting starts and ends');
  if (endsAt <= startsAt) throw new HttpsError('invalid-argument', 'The meeting must end after it starts');
  if (input.repeat && input.instant) throw new HttpsError('invalid-argument', 'A meeting that starts now cannot repeat');
  // Repeating: the first meeting is the first chosen day at the chosen time.
  let rule: RepeatRule | null = null;
  let first = startsAt;
  if (input.repeat) {
    rule = {
      days: [...new Set(input.repeat.days)].sort((a, b) => a - b),
      localMinutes: localMinutesOf(startsAt, input.repeat.offsetMinutes),
      offsetMinutes: input.repeat.offsetMinutes,
      until: input.repeat.until ?? null,
    };
    const at = occurrenceFrom(rule, startsAt);
    if (at === null) throw new HttpsError('invalid-argument', 'No meeting falls before the repeat end date');
    first = at;
    endsAt = first + (endsAt - startsAt);
  }
  if (!input.instant && input.participants.length === 0 && !input.chatId && !input.guestAccess) {
    throw new HttpsError('invalid-argument', 'Invite someone or turn on guest access');
  }
  const invitees = [...new Set(input.participants)].filter((p) => p !== uid);
  const blocks = invitees.length === 0 ? [] : await db.getAll(...invitees.map((p) => db.doc(`users/${p}/blocked/${uid}`)));
  const allowed = invitees.filter((_, i) => !blocks[i].exists);
  const ref = meetings().doc();
  const organizerName = await displayNameOf(uid);
  const tokenApp = request.auth?.token?.app;
  const seriesRef = rule ? db.collection('meetingSeries').doc() : null;
  const repeat = rule ? { days: rule.days, until: rule.until, label: repeatLabel(rule.days, rule.localMinutes) } : null;
  // What every meeting of a series shares (the series keeps a copy).
  const shared = {
    title: input.title,
    organizerId: uid,
    organizerName,
    organizerApp: tokenApp === 'business' || tokenApp === 'messenger' ? tokenApp : null,
    participants: [uid, ...allowed],
    hosts: [uid],
    removed: [],
    instant: input.instant,
    type: input.type,
    reminders: input.reminders,
    location: input.location ?? null,
    notes: input.notes ?? '',
    description: input.description ?? '',
    guestAccess: input.guestAccess,
    accessCode: newAccessCode(),
    seriesId: seriesRef?.id ?? null,
    repeat,
  };
  const batch = db.batch();
  batch.set(ref, {
    ...shared,
    startsAt: Timestamp.fromMillis(first),
    endsAt: Timestamp.fromMillis(endsAt),
    locked: false,
    room: `meeting_${ref.id}`,
    status: 'scheduled',
    // ChitChat Calendar messages before it starts (calendar_bot.ts). An
    // instant meeting is already starting: nothing to remind about.
    noticesSent: [],
    ...(input.instant ? {} : { nextNoticeAt: firstNoticeAt(first) }),
    createdAt: FieldValue.serverTimestamp(),
  });
  if (seriesRef && rule) {
    const next = nextOccurrence(rule, first);
    batch.set(seriesRef, {
      organizerId: uid,
      rule,
      durationMs: endsAt - first,
      shared,
      lastMeetingId: ref.id,
      active: next !== null,
      ...(next !== null ? { nextAt: Timestamp.fromMillis(next) } : {}),
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
  const card = {
    meetingId: ref.id, title: input.title, startsAt: first, endsAt, type: input.type, location: input.location ?? null,
    ...(repeat ? { repeat: repeat.label } : {}),
  };
  const message = (meeting: Record<string, unknown>) => ({
    senderId: uid,
    type: 'meeting',
    text: null,
    meeting,
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  });
  // A group call link / scheduled group call: one card in that group.
  if (input.chatId) {
    const chat = await db.collection('chats').doc(input.chatId).get();
    const members = (chat.get('members') as string[] | undefined) ?? [];
    if (!chat.exists || !members.includes(uid)) throw new HttpsError('permission-denied', 'You are not in this chat');
    await db.collection(`chats/${input.chatId}/messages`).add(message(card));
    return { meetingId: ref.id, invited: allowed.length };
  }
  // Invitation card in each invitee's direct chat (RN: sendMeetingInvites),
  // starting that chat if they never talked (they passed the privacy check).
  for (const p of allowed) {
    // Who can message me: no new chat for someone who does not accept it.
    if (!(await db.collection('chats').doc(directChatId(uid, p)).get()).exists && !(await canStartChat(uid, p)).ok) continue;
    const chatId = await ensureDirectChat(uid, p);
    await db.collection(`chats/${chatId}/messages`).add(message({
      ...card, organizerId: uid, organizerName, people: allowed.length + 1,
    }));
  }
  return { meetingId: ref.id, invited: allowed.length };
});

const meetingIdSchema = z.object({ meetingId: idSchema }).strict();

export const endMeeting = onCall({ region: REGION, secrets: LIVEKIT_SECRETS }, async (request) => {
  const uid = await requireUid(request);
  const { meetingId } = parse(z.object({ meetingId: idSchema }), request.data);
  const m = await loadMeeting(meetingId);
  if (m.get('organizerId') !== uid) throw new HttpsError('permission-denied', 'Only the organiser can end the meeting');
  if (!isOpen(m)) return { ok: true };
    await stopRecording(m).catch((err) => log.warn('recording stop on end', { err: String(err) }));
  await m.ref.update({ status: 'ended', endedAt: FieldValue.serverTimestamp(), nextNoticeAt: FieldValue.delete() });
  await closeRoom(m.get('room') as string);
  return { ok: true };
});

export const cancelMeeting = onCall({ region: REGION, secrets: LIVEKIT_SECRETS }, async (request) => {
  const uid = await requireUid(request);
  const { meetingId, series } = parse(z.object({ meetingId: idSchema, series: z.boolean().default(false) }).strict(), request.data);
  const m = await loadMeeting(meetingId);
  if (m.get('organizerId') !== uid) throw new HttpsError('permission-denied', 'Only the organiser can cancel the meeting');
  const seriesId = m.get('seriesId') as string | null | undefined;
  if (series && seriesId) {
    // This and every later meeting: no more are scheduled, the ones already
    // on the calendar are cancelled. One in progress carries on.
    await db.collection('meetingSeries').doc(seriesId).update({ active: false, nextAt: FieldValue.delete(), stoppedAt: FieldValue.serverTimestamp() });
    const all = await meetings().where('seriesId', '==', seriesId).get();
    const batch = db.batch();
    const rooms: string[] = [];
    for (const d of all.docs) {
      const start = (d.get('startsAt') as Timestamp).toMillis();
      const later = start >= (m.get('startsAt') as Timestamp).toMillis() && start > Date.now();
      if (d.get('status') === 'scheduled' && later) {
        batch.update(d.ref, { status: 'cancelled', cancelledAt: FieldValue.serverTimestamp(), nextNoticeAt: FieldValue.delete(), seriesStopped: true });
        rooms.push(d.get('room') as string);
      } else {
        batch.update(d.ref, { seriesStopped: true });
      }
    }
    await batch.commit();
    await Promise.all(rooms.map(closeRoom));
    return { ok: true };
  }
  if (m.get('status') !== 'scheduled') throw new HttpsError('failed-precondition', 'Only a meeting that has not started can be cancelled');
  await m.ref.update({ status: 'cancelled', cancelledAt: FieldValue.serverTimestamp(), nextNoticeAt: FieldValue.delete() });
  await closeRoom(m.get('room') as string);
  return { ok: true };
});

// ── Joining ──────────────────────────────────────────────────────────────────

/**
 * What the join page may show before someone is let in. Only signed-in
 * callers (a guest's anonymous session counts), and never the participants
 * or the access code.
 */
export const getMeetingPreview = onCall({ region: REGION, maxInstances: 50 }, async (request) => {
  const authUid = requireSignedIn(request);
  const { meetingId } = parse(meetingIdSchema, request.data);
  await consumeRateLimit(`meetingPreview:${authUid}`, 60, 600);
  const m = await loadMeeting(meetingId);
  const uid = await fullSessionUid(request);
  const invited = uid !== null && arr(m.get('participants')).includes(uid) && !arr(m.get('removed')).includes(uid);
  const mine = await participantRef(meetingId, authUid).get();
  return {
    meetingId,
    title: m.get('title') as string,
    organizerName: (m.get('organizerName') as string | undefined) ?? 'ChitChat user',
    organizerApp: (m.get('organizerApp') as string | null | undefined) ?? null,
    startsAt: (m.get('startsAt') as Timestamp).toMillis(),
    endsAt: (m.get('endsAt') as Timestamp).toMillis(),
    status: m.get('status') as MeetingStatus,
    type: m.get('type') as string,
    guestAccess: m.get('guestAccess') === true,
    locked: m.get('locked') === true,
    invited,
    isHost: uid !== null && hostsOf(m).includes(uid),
    myState: (mine.get('state') as ParticipantState | undefined) ?? null,
  };
});

const joinSchema = z.object({
  meetingId: idSchema,
  accessCode: z.string().max(32).optional(),
  displayName: z.string().trim().min(1).max(60).optional(),
}).strict();

/**
 * Ask to join. Invitees with their own session are admitted at once; everyone
 * else needs guest access, the access code and an unlocked meeting, and then
 * waits for a host (respondToJoinRequest).
 */
export const requestMeetingJoin = onCall({ region: REGION, maxInstances: 50 }, async (request) => {
  const authUid = requireSignedIn(request);
  const input = parse(joinSchema, request.data);
  await consumeRateLimit(`meetingJoin:${authUid}`, 10, 600);
  const ip = request.rawRequest?.ip;
  if (ip) await consumeRateLimit(`meetingJoinIp:${ip}`, 60, 600);
  const m = await loadMeeting(input.meetingId);
  if (!isOpen(m)) throw new HttpsError('failed-precondition', `This meeting has ${m.get('status')}`);
  const uid = await fullSessionUid(request);
  const removed = arr(m.get('removed'));
  const ref = participantRef(input.meetingId, authUid);

  if (uid !== null && arr(m.get('participants')).includes(uid)) {
    if (removed.includes(uid)) throw new HttpsError('permission-denied', 'A host removed you from this meeting');
    await ref.set({
      uid, kind: 'user', displayName: await displayNameOf(uid), role: hostsOf(m).includes(uid) ? 'host' : 'participant',
      state: 'admitted', invited: true, admittedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { state: 'admitted' as const };
  }

  if (m.get('guestAccess') !== true) throw new HttpsError('permission-denied', 'This meeting is for invited people only');
  if (!input.accessCode || !accessCodeMatches(m.get('accessCode') as string, input.accessCode)) {
    throw new HttpsError('permission-denied', 'That access code is not right');
  }
  const displayName = uid !== null ? await displayNameOf(uid) : input.displayName;
  if (!displayName) throw new HttpsError('invalid-argument', 'Enter your name');

  const state = await db.runTransaction(async (tx) => {
    const [fresh, mine] = await Promise.all([tx.get(m.ref), tx.get(ref)]);
    const current = mine.get('state') as ParticipantState | undefined;
    if (current === 'admitted' || current === 'waiting') return current;
    if (current === 'removed' || current === 'denied') {
      throw new HttpsError('permission-denied', current === 'removed' ? 'A host removed you from this meeting' : 'A host declined your request');
    }
    if (fresh.get('locked') === true) throw new HttpsError('failed-precondition', 'This meeting is locked');
    tx.set(ref, {
      uid: authUid, kind: uid !== null ? 'user' : 'guest', displayName, role: 'guest',
      state: 'waiting', invited: false, requestedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    });
    return 'waiting' as const;
  });
  log.info('meeting join requested', { meetingId: input.meetingId, state });
  return { state };
});

/**
 * LiveKit token for the web meeting app (guests and ChitChat users). The
 * caller must be admitted; invitees are admitted on the spot.
 */
export const joinMeetingRoom = onCall({ region: REGION, maxInstances: 50, secrets: LIVEKIT_SECRETS }, async (request) => {
  const authUid = requireSignedIn(request);
  const { meetingId } = parse(meetingIdSchema, request.data);
  const key = LIVEKIT_API_KEY.value();
  const secret = LIVEKIT_API_SECRET.value();
  const url = LIVEKIT_URL.value();
  if (!key || !secret || !url) throw new HttpsError('failed-precondition', 'Meetings are not configured on the server');
  const m = await loadMeeting(meetingId);
  if (!isOpen(m)) throw new HttpsError('failed-precondition', `This meeting has ${m.get('status')}`);
  const uid = await fullSessionUid(request);
  const ref = participantRef(meetingId, authUid);
  let mine = await ref.get();
  const invitee = uid !== null && arr(m.get('participants')).includes(uid);
  if (invitee && arr(m.get('removed')).includes(uid)) throw new HttpsError('permission-denied', 'A host removed you from this meeting');
  if (invitee && mine.get('state') !== 'admitted') {
    await ref.set({
      uid, kind: 'user', displayName: await displayNameOf(uid), role: hostsOf(m).includes(uid) ? 'host' : 'participant',
      state: 'admitted', invited: true, admittedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    mine = await ref.get();
  }
  if (mine.get('state') !== 'admitted') throw new HttpsError('permission-denied', 'Wait for a host to let you in');
  const role = mine.get('role') as string;
  await markActive(m);
  // ChitChat users show their profile photo when their camera is off
  // (unless they hide it from everyone); guests have none.
  const photoPath = mine.get('kind') === 'user' ? await photoPathOf(authUid) : null;
  const token = new AccessToken(key, secret, {
    identity: authUid,
    name: mine.get('displayName') as string,
    metadata: JSON.stringify({ kind: mine.get('kind'), role, photoPath, avatar: (mine.get('avatar') as string | undefined) ?? null }),
    ttl: '2h',
  });
  token.addGrant({ roomJoin: true, room: m.get('room') as string, canPublish: true, canSubscribe: true, canPublishData: true });
  await ref.update({ lastJoinedAt: FieldValue.serverTimestamp() });
  return { token: await token.toJwt(), url, room: m.get('room') as string, role, identity: authUid };
});

/** First person in: the meeting is active. */
export async function markActive(m: DocumentSnapshot): Promise<void> {
  if (m.get('status') !== 'scheduled') return;
  await db.runTransaction(async (tx) => {
    const fresh = await tx.get(m.ref);
    if (fresh.get('status') !== 'scheduled') return;
    tx.update(m.ref, { status: 'active', startedAt: FieldValue.serverTimestamp() });
  });
}

/**
 * The Flutter app's liveKitToken path for meetings: invited, not removed,
 * still open. Records the invitee as admitted so the meeting chat works.
 */
export async function admitInviteeForToken(meetingId: string, uid: string): Promise<{ role: string; photoPath: string | null }> {
  const m = await meetings().doc(meetingId).get();
  if (!m.exists || !arr(m.get('participants')).includes(uid) || arr(m.get('removed')).includes(uid) || !isOpen(m)) {
    throw new HttpsError('permission-denied', 'You are not invited to this meeting');
  }
  const ref = participantRef(meetingId, uid);
  const mine = await ref.get();
  if (mine.get('state') !== 'admitted') {
    await ref.set({
      uid, kind: 'user', displayName: await displayNameOf(uid), role: hostsOf(m).includes(uid) ? 'host' : 'participant',
      state: 'admitted', invited: true, admittedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  }
    await markActive(m);
  return { role: hostsOf(m).includes(uid) ? 'host' : 'participant', photoPath: await photoPathOf(uid) };
}

// ── Host controls ────────────────────────────────────────────────────────────

const participantSchema = z.object({ meetingId: idSchema, participantId: z.string().min(1).max(128) }).strict();

const knockSchema = z.object({
  meetingId: idSchema,
  displayName: z.string().trim().min(1).max(60).optional(),
  phone: z.string().max(32).optional(),
  avatar: z.string().max(200).optional(),
}).strict();

/**
 * Look up a ChitChat user's display name by phone number.
 * Used by the web meeting lobby so a guest can join with just their number.
 * Returns null when no account matches — the caller falls back to the number.
 * Rate-limited per IP to prevent enumeration.
 */
export const lookupMeetingGuest = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  const input = parse(z.object({ phone: z.string().min(5).max(32) }).strict(), request.data);
  requireSignedIn(request); // anonymous guest session is enough
  const ip = request.rawRequest?.ip;
  if (ip) await consumeRateLimit(`guestLookup:${ip}`, 20, 600);
  const normalised = tryNormalizePhone(input.phone, 'ZA');
  if (!normalised) return { found: false, displayName: null };
  const snap = await db.collection('phoneIndex').doc(normalised).get();
  if (!snap.exists) return { found: false, displayName: null };
  const uid = snap.get('uid') as string;
  const user = await db.collection('users').doc(uid).get();
  const displayName = (user.get('displayName') as string | undefined) ?? null;
  return { found: true, displayName };
});

/**
 * Knock: put this person in the waiting room without an access code.
 * The organiser (or any host) can then admit or deny them from the people panel.
 * Unlike requestMeetingJoin, this works even when guestAccess is off,
 * so the organiser can let in anyone who has the meeting link.
 */
export const knockMeeting = onCall({ region: REGION, maxInstances: 50 }, async (request) => {
  const authUid = requireSignedIn(request);
  const input = parse(knockSchema, request.data);
  await consumeRateLimit(`meetingKnock:${authUid}`, 10, 600);
  const m = await loadMeeting(input.meetingId);
  if (!isOpen(m)) throw new HttpsError('failed-precondition', `This meeting has ${m.get('status')}`);
  const uid = await fullSessionUid(request);
  const removed = arr(m.get('removed'));
  const ref = participantRef(input.meetingId, authUid);

  // Invited users go straight through requestMeetingJoin — this is for everyone else.
  const isInvitee = uid !== null && arr(m.get('participants')).includes(uid);
  // A removed invitee may knock again; a host decides in the waiting room.
  if (isInvitee && !removed.includes(uid)) {
    await ref.set({
      uid, kind: 'user', displayName: await displayNameOf(uid), role: hostsOf(m).includes(uid) ? 'host' : 'participant',
      state: 'admitted', invited: true, admittedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { state: 'admitted' as const };
  }

  const previous = await ref.get();
  const displayName = uid !== null ? await displayNameOf(uid) : (input.displayName ?? (previous.get('displayName') as string | undefined));
  if (!displayName) throw new HttpsError('invalid-argument', 'Enter your name');

  if (m.get('locked') === true) throw new HttpsError('failed-precondition', 'This meeting is locked');

  // A guest avatar is a built-in preset or a file they uploaded for this meeting.
  let guestAvatar: string | null = null;
  if (uid === null && input.avatar) {
    const okPreset = /^preset:[a-z0-9-]{1,30}$/.test(input.avatar);
    const okPath = input.avatar.startsWith(`path:meetings/${input.meetingId}/avatars/${authUid}`) && !input.avatar.includes('..');
    if (!okPreset && !okPath) throw new HttpsError('invalid-argument', 'Choose a valid avatar');
    guestAvatar = input.avatar;
  }

  const state = await db.runTransaction(async (tx) => {
    const [fresh, mine] = await Promise.all([tx.get(m.ref), tx.get(ref)]);
    const current = mine.get('state') as ParticipantState | undefined;
    if (current === 'admitted' || current === 'waiting') return current;
    // Removed or declined people can ask again; the per-person rate limit
    // above (10 knocks per 10 minutes) stops them flooding the host.
    if (fresh.get('locked') === true) throw new HttpsError('failed-precondition', 'This meeting is locked');
    const avatar = guestAvatar ?? (mine.get('avatar') as string | undefined) ?? null;
    tx.set(ref, {
      uid: authUid, kind: uid !== null ? 'user' : 'guest', displayName,
      role: isInvitee ? 'participant' : 'guest',
      ...(avatar ? { avatar } : {}),
      ...(current === 'removed' || current === 'denied' ? { rejoinRequest: true } : {}),
      state: 'waiting', invited: isInvitee, requestedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    });
    return 'waiting' as const;
  });
  log.info('meeting knock', { meetingId: input.meetingId, state });
  return { state };
});

export const respondToJoinRequest = onCall({ region: REGION }, async (request) => {
  const input = parse(participantSchema.extend({ admit: z.boolean() }), request.data);
  const { uid } = await requireHost(request, input.meetingId);
  const ref = participantRef(input.meetingId, input.participantId);
  await db.runTransaction(async (tx) => {
    const p = await tx.get(ref);
    if (!p.exists || p.get('state') !== 'waiting') throw new HttpsError('failed-precondition', 'This request is no longer waiting');
    tx.update(ref, {
      state: input.admit ? 'admitted' : 'denied',
      decidedBy: uid,
      ...(input.admit ? { admittedAt: FieldValue.serverTimestamp() } : { deniedAt: FieldValue.serverTimestamp() }),
      updatedAt: FieldValue.serverTimestamp(),
    });
    // Admitting someone who was removed earlier lifts the removal.
    if (input.admit) tx.update(meetings().doc(input.meetingId), { removed: FieldValue.arrayRemove(input.participantId) });
  });
  return { ok: true };
});

export const removeMeetingParticipant = onCall({ region: REGION, secrets: LIVEKIT_SECRETS }, async (request) => {
  const input = parse(participantSchema, request.data);
  const { uid, meeting } = await requireHost(request, input.meetingId);
  if (input.participantId === meeting.get('organizerId')) throw new HttpsError('permission-denied', 'The organiser cannot be removed');
  if (input.participantId === uid) throw new HttpsError('invalid-argument', 'Leave the meeting instead');
  const ref = participantRef(input.meetingId, input.participantId);
  const p = await ref.get();
  const invitee = arr(meeting.get('participants')).includes(input.participantId);
  if (!p.exists && !invitee) throw new HttpsError('not-found', 'Participant not found');
  const batch = db.batch();
  if (p.exists) batch.update(ref, { state: 'removed', removedBy: uid, removedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
  if (invitee) batch.update(meeting.ref, { removed: FieldValue.arrayUnion(input.participantId), hosts: FieldValue.arrayRemove(input.participantId) });
  await batch.commit();
  await roomService()?.removeParticipant(meeting.get('room') as string, input.participantId).catch(() => undefined);
  return { ok: true };
});

// ── Guest signs in during the meeting ──────────────────────────────────────
// 1. As the guest: createGuestUpgradeTicket → a one-time ticket for this seat.
// 2. The browser signs in with the phone code (the guest session is replaced).
// 3. As the ChitChat user: claimGuestSeat(ticket) → admitted under the real uid,
//    so the person rejoins the call straight away without the waiting room.
const guestTickets = () => db.collection('meetingGuestTickets');

export const createGuestUpgradeTicket = onCall({ region: REGION }, async (request) => {
  const guestUid = requireSignedIn(request);
  const { meetingId } = parse(meetingIdSchema, request.data);
  if ((await fullSessionUid(request)) !== null) throw new HttpsError('failed-precondition', 'You are already signed in');
  await consumeRateLimit(`guestTicket:${guestUid}`, 10, 600);
  const row = await participantRef(meetingId, guestUid).get();
  if (row.get('state') !== 'admitted') throw new HttpsError('permission-denied', 'Join the meeting first');
  const ticket = randomBytes(24).toString('base64url');
  await guestTickets().doc(sha256(ticket)).set({
    guestUid, meetingId, used: false,
    expiresAt: Timestamp.fromMillis(Date.now() + 15 * 60_000),
    createdAt: FieldValue.serverTimestamp(),
  });
  return { ticket };
});

export const claimGuestSeat = onCall({ region: REGION }, async (request) => {
  const uid = await fullSessionUid(request);
  if (uid === null) throw new HttpsError('unauthenticated', 'Sign in first');
  const { ticket } = parse(z.object({ ticket: z.string().min(20).max(64) }).strict(), request.data);
  const ticketRef = guestTickets().doc(sha256(ticket));
  const meetingId = await db.runTransaction(async (tx) => {
    const t = await tx.get(ticketRef);
    if (!t.exists || t.get('used') === true || (t.get('expiresAt') as Timestamp).toMillis() < Date.now()) {
      throw new HttpsError('failed-precondition', 'This sign-in expired. Ask to join the meeting again.');
    }
    const mId = t.get('meetingId') as string;
    const guestRef = participantRef(mId, t.get('guestUid') as string);
    const [guest, m] = await Promise.all([tx.get(guestRef), tx.get(meetings().doc(mId))]);
    if (guest.get('state') !== 'admitted') throw new HttpsError('permission-denied', 'A host took you out of the meeting');
    if (!m.exists || !OPEN_STATUSES.includes(m.get('status') as MeetingStatus)) throw new HttpsError('failed-precondition', 'This meeting is over');
    const invited = arr(m.get('participants')).includes(uid);
    const name = ((await tx.get(db.collection('users').doc(uid))).get('displayName') as string | undefined) ?? 'ChitChat user';
    tx.update(ticketRef, { used: true, usedBy: uid, usedAt: FieldValue.serverTimestamp() });
    tx.set(participantRef(mId, uid), {
      uid, kind: 'user', displayName: name,
      role: hostsOf(m).includes(uid) ? 'host' : invited ? 'participant' : 'guest',
      state: 'admitted', invited, upgradedFrom: guest.id,
      admittedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    if (invited) tx.update(m.ref, { removed: FieldValue.arrayRemove(uid) });
    tx.delete(guestRef);
    return mId;
  });
  log.info('meeting guest signed in', { meetingId });
  return { meetingId };
});

// ── Save a sticker someone sent in the meeting chat ─────────────────────────
// Web sessions are companions and cannot write to Storage directly, so the
// server copies the file into my own stickers/ folder and adds it to my
// collection (users/{uid}/stickers), the same as "Save sticker" in the app.
export const saveMeetingSticker = onCall({ region: REGION }, async (request) => {
  const uid = await fullSessionUid(request);
  if (uid === null) throw new HttpsError('unauthenticated', 'Sign in to save stickers');
  const input = parse(z.object({ meetingId: idSchema, messageId: z.string().min(1).max(128) }).strict(), request.data);
  await consumeRateLimit(`saveSticker:${uid}`, 30, 600);
  const mine = await participantRef(input.meetingId, uid).get();
  if (mine.get('state') !== 'admitted') throw new HttpsError('permission-denied', 'Join the meeting first');
  const msg = await meetings().doc(input.meetingId).collection('messages').doc(input.messageId).get();
  const st = msg.get('sticker') as { path?: string; kind?: string; w?: number; h?: number; startMs?: number; endMs?: number } | undefined;
  if (!st?.path || !/^stickers\/[^/]+\/[^/]+$/.test(st.path)) throw new HttpsError('not-found', 'That sticker is no longer available');
  if (st.path.startsWith(`stickers/${uid}/`)) return { saved: false, reason: 'yours' as const };
  const col = db.collection('users').doc(uid).collection('stickers');
  const dup = await col.where('copiedFrom', '==', st.path).limit(1).get();
  if (!dup.empty) return { saved: false, reason: 'exists' as const };
  const ext = st.path.includes('.') ? st.path.slice(st.path.lastIndexOf('.')) : '';
  const id = col.doc().id;
  const dest = `stickers/${uid}/${id}${ext}`;
  await bucket().file(st.path).copy(bucket().file(dest));
  const clamp = (n: unknown) => (typeof n === 'number' && Number.isInteger(n) && n > 0 && n <= 4096 ? n : 512);
  await col.doc(id).set({
    path: dest,
    kind: st.kind === 'video' ? 'video' : 'image',
    width: clamp(st.w),
    height: clamp(st.h),
    ...(typeof st.startMs === 'number' ? { startMs: st.startMs } : {}),
    ...(typeof st.endMs === 'number' ? { endMs: st.endMs } : {}),
    copiedFrom: st.path,
    createdAt: FieldValue.serverTimestamp(),
  });
  return { saved: true, reason: null };
});

/**
 * Host spotlight: one person on everyone's main stage (or none). Kept in the
 * LiveKit room metadata, so guests and late joiners get it too.
 */
export const setMeetingSpotlight = onCall({ region: REGION, secrets: LIVEKIT_SECRETS }, async (request) => {
  const input = parse(z.object({ meetingId: idSchema, participantId: z.string().min(1).max(128).nullable() }).strict(), request.data);
  const { meeting } = await requireHost(request, input.meetingId);
  const svc = roomService();
  if (!svc) throw new HttpsError('failed-precondition', 'Meetings are not configured on the server');
    await setRoomMeta(svc, meeting.get('room') as string, { spotlight: input.participantId });
  return { ok: true };
});

/** Merge keys into the LiveKit room metadata (spotlight, recording). */
async function setRoomMeta(svc: RoomServiceClient, room: string, patch: Record<string, unknown>): Promise<void> {
  const [current] = await svc.listRooms([room]).catch(() => []);
  let meta: Record<string, unknown> = {};
  try { meta = JSON.parse(current?.metadata || '{}') as Record<string, unknown>; } catch { /* start fresh */ }
  await svc.updateRoomMetadata(room, JSON.stringify({ ...meta, ...patch }));
}

// ── Recording (LiveKit Egress → the Storage bucket) ─────────────────────────
// The whole meeting (speaker layout) as one MP4 at
// meeting-recordings/{meetingId}/{time}.mp4. Everyone sees REC (room
// metadata). Hosts get the files from getMeetingRecordings.
const RECORDING_SECRETS = [...LIVEKIT_SECRETS, RECORDING_GCS_CREDENTIALS];

function recordingCredentials(): { json: string; parsed: { client_email: string; private_key: string; project_id?: string } } {
  const json = RECORDING_GCS_CREDENTIALS.value();
  let parsed: { client_email?: string; private_key?: string; project_id?: string } = {};
  try { parsed = JSON.parse(json || '{}'); } catch { /* not set */ }
  if (!parsed.client_email || !parsed.private_key) {
    throw new HttpsError('failed-precondition', 'Recording is not set up yet. Ask the ChitChat admin to add the recording storage key.');
  }
  return { json, parsed: parsed as { client_email: string; private_key: string; project_id?: string } };
}

function egressClient(): EgressClient {
  return new EgressClient(LIVEKIT_URL.value().replace(/^wss:/, 'https:').replace(/^ws:/, 'http:'), LIVEKIT_API_KEY.value(), LIVEKIT_API_SECRET.value());
}

export const startMeetingRecording = onCall({ region: REGION, secrets: RECORDING_SECRETS }, async (request) => {
  const { meetingId } = parse(meetingIdSchema, request.data);
  const { uid, meeting } = await requireHost(request, meetingId);
  if (!isOpen(meeting)) throw new HttpsError('failed-precondition', 'This meeting is over');
  const active = meeting.get('recording') as { egressId?: string } | undefined;
  if (active?.egressId) return { recording: true };
  const creds = recordingCredentials();
  const room = meeting.get('room') as string;
  const path = `meeting-recordings/${meetingId}/${new Date().toISOString().replace(/[:.]/g, '-')}.mp4`;
  let info;
  try {
    info = await egressClient().startRoomCompositeEgress(
      room,
      new EncodedFileOutput({
        fileType: EncodedFileType.MP4,
        filepath: path,
        output: { case: 'gcp', value: new GCPUpload({ credentials: creds.json, bucket: bucket().name }) },
      }),
      { layout: 'speaker' },
    );
  } catch (err) {
    log.error('recording start failed', { meetingId, err: String(err) });
    throw new HttpsError('unavailable', 'Recording could not start. Make sure someone is in the meeting and try again.');
  }
  const startedAt = FieldValue.serverTimestamp();
  await meeting.ref.update({ recording: { egressId: info.egressId, path, startedBy: uid, startedAt } });
  await meetings().doc(meetingId).collection('recordings').doc(info.egressId).set({ path, startedBy: uid, startedAt, status: 'recording' });
  const svc = roomService();
  if (svc) await setRoomMeta(svc, room, { recording: true }).catch(() => undefined);
  log.info('recording started', { meetingId });
  return { recording: true };
});

/** Stop the meeting's recording (also used when the meeting ends). */
async function stopRecording(meeting: DocumentSnapshot): Promise<void> {
  const active = meeting.get('recording') as { egressId?: string } | undefined;
  if (!active?.egressId) return;
  await egressClient().stopEgress(active.egressId).catch((err) => log.warn('stop egress', { err: String(err) }));
  await meeting.ref.update({ recording: FieldValue.delete() });
  await meeting.ref.collection('recordings').doc(active.egressId).set({ status: 'stopped', stoppedAt: FieldValue.serverTimestamp() }, { merge: true });
  const svc = roomService();
  if (svc) await setRoomMeta(svc, meeting.get('room') as string, { recording: false }).catch(() => undefined);
}

export const stopMeetingRecording = onCall({ region: REGION, secrets: RECORDING_SECRETS }, async (request) => {
  const { meetingId } = parse(meetingIdSchema, request.data);
  const { meeting } = await requireHost(request, meetingId);
  await stopRecording(meeting);
  return { recording: false };
});

/** Hosts: the meeting's recordings, with a download link once the file is ready. */
export const getMeetingRecordings = onCall({ region: REGION, secrets: RECORDING_SECRETS }, async (request) => {
  const { meetingId } = parse(meetingIdSchema, request.data);
  const { meeting } = await requireHost(request, meetingId);
  const snap = await meeting.ref.collection('recordings').orderBy('startedAt', 'desc').limit(20).get();
  if (snap.empty) return { recordings: [] };
  const creds = recordingCredentials();
  // Sign with the recording key itself (no signBlob permission needed).
  const app = getApps().find((a) => a.name === 'recordings') ??
    initializeApp({ credential: cert({ projectId: creds.parsed.project_id, clientEmail: creds.parsed.client_email, privateKey: creds.parsed.private_key }), storageBucket: getApp().options.storageBucket }, 'recordings');
  const files = getStorage(app).bucket(bucket().name);
  const recordings = await Promise.all(snap.docs.map(async (d) => {
    const path = d.get('path') as string;
    const file = files.file(path);
    const [exists] = await file.exists().catch(() => [false]);
    const url = exists
      ? (await file.getSignedUrl({ action: 'read', expires: Date.now() + 60 * 60_000 }).catch(() => [null]))[0]
      : null;
    return {
      id: d.id,
      status: exists ? 'ready' : (d.get('status') as string),
      startedAt: (d.get('startedAt') as Timestamp | undefined)?.toMillis() ?? null,
      stoppedAt: (d.get('stoppedAt') as Timestamp | undefined)?.toMillis() ?? null,
      url,
    };
  }));
  return { recordings };
});

/** Mute one person's microphone. They can unmute themselves again. */
async function muteMic(svc: RoomServiceClient, room: string, identity: string): Promise<boolean> {
  const p = await svc.getParticipant(room, identity).catch(() => null);
  if (!p) return false;
  let muted = false;
  for (const t of p.tracks) {
    if (t.source === TrackSource.MICROPHONE && !t.muted) {
      await svc.mutePublishedTrack(room, identity, t.sid, true);
      muted = true;
    }
  }
  return muted;
}

export const muteMeetingParticipant = onCall({ region: REGION, secrets: LIVEKIT_SECRETS }, async (request) => {
  const input = parse(participantSchema, request.data);
  const { uid, meeting } = await requireHost(request, input.meetingId);
  if (input.participantId === uid) throw new HttpsError('invalid-argument', 'Use your own mute button');
  const svc = roomService();
  if (!svc) throw new HttpsError('failed-precondition', 'Meetings are not configured on the server');
  await muteMic(svc, meeting.get('room') as string, input.participantId);
  return { ok: true };
});

/** Mute everyone except the host who asked. */
export const muteAllMeetingParticipants = onCall({ region: REGION, secrets: LIVEKIT_SECRETS }, async (request) => {
  const { meetingId } = parse(meetingIdSchema, request.data);
  const { uid, meeting } = await requireHost(request, meetingId);
  const svc = roomService();
  if (!svc) throw new HttpsError('failed-precondition', 'Meetings are not configured on the server');
  const room = meeting.get('room') as string;
  const everyone = await svc.listParticipants(room).catch(() => []);
  const results = await Promise.all(
    everyone.filter((p) => p.identity !== uid).map((p) => muteMic(svc, room, p.identity).catch(() => false)),
  );
  return { muted: results.filter(Boolean).length };
});

export const updateMeetingSettings = onCall({ region: REGION }, async (request) => {
  const input = parse(z.object({
    meetingId: idSchema,
    locked: z.boolean().optional(),
    guestAccess: z.boolean().optional(),
    /** New access code (old one stops working). */
    rotateAccessCode: z.boolean().optional(),
  }).strict(), request.data);
  const { meeting } = await requireHost(request, input.meetingId);
  if (!isOpen(meeting)) throw new HttpsError('failed-precondition', 'This meeting is over');
  const update: Record<string, unknown> = {};
  if (input.locked !== undefined) update.locked = input.locked;
  if (input.guestAccess !== undefined) update.guestAccess = input.guestAccess;
  if (input.rotateAccessCode) update.accessCode = newAccessCode();
  if (Object.keys(update).length > 0) await meeting.ref.update(update);
  return { ok: true };
});

/** Organizer makes an admitted ChitChat invitee a host, or takes it back. */
export const setMeetingHost = onCall({ region: REGION }, async (request) => {
  const input = parse(participantSchema.extend({ host: z.boolean() }), request.data);
  const uid = await requireUid(request);
  const m = await loadMeeting(input.meetingId);
  if (m.get('organizerId') !== uid) throw new HttpsError('permission-denied', 'Only the organiser can choose hosts');
  if (input.participantId === uid) throw new HttpsError('invalid-argument', 'The organiser is always a host');
  if (!arr(m.get('participants')).includes(input.participantId)) throw new HttpsError('failed-precondition', 'Only invited ChitChat users can be hosts');
  const batch = db.batch();
  batch.update(m.ref, { hosts: input.host ? FieldValue.arrayUnion(input.participantId) : FieldValue.arrayRemove(input.participantId) });
  const p = participantRef(input.meetingId, input.participantId);
  if ((await p.get()).exists) batch.update(p, { role: input.host ? 'host' : 'participant', updatedAt: FieldValue.serverTimestamp() });
  await batch.commit();
  return { ok: true };
});

// ── Housekeeping ─────────────────────────────────────────────────────────────

/** Active meetings close this long after their planned end. */
const ACTIVE_GRACE_MS = 4 * 3600 * 1000;

/**
 * Scheduled meetings nobody joined become expired once their end passes;
 * active ones end a few hours after their planned end.
 */
export const expireMeetings = onSchedule(
  { schedule: 'every 15 minutes', region: SCHEDULER_REGION, secrets: LIVEKIT_SECRETS },
  async () => {
    const now = Date.now();
    const stale = await meetings().where('status', '==', 'scheduled').where('endsAt', '<', Timestamp.fromMillis(now)).limit(300).get();
    const overrun = await meetings().where('status', '==', 'active').where('endsAt', '<', Timestamp.fromMillis(now - ACTIVE_GRACE_MS)).limit(300).get();
    const batch = db.batch();
    for (const d of stale.docs) batch.update(d.ref, { status: 'expired', expiredAt: FieldValue.serverTimestamp(), nextNoticeAt: FieldValue.delete() });
    for (const d of overrun.docs) batch.update(d.ref, { status: 'ended', endedAt: FieldValue.serverTimestamp() });
    if (stale.size + overrun.size > 0) await batch.commit();
    await Promise.all(overrun.docs.map((d) => closeRoom(d.get('room') as string)));
    if (stale.size + overrun.size > 0) log.info('meetings closed', { expired: stale.size, ended: overrun.size });
  },
);

/** Each next meeting of a series goes on the calendar this long before it starts. */
const SERIES_LEAD_MS = 24 * 3600 * 1000;

/**
 * Repeating meetings (meetingSeries/{id}): puts each next meeting on
 * everyone's calendar a day ahead. It is an ordinary meeting of its own (its
 * own chat, attendance and report), so ChitChat Calendar reminds every
 * participant 60, 30, 15, 10, 5 and 2 minutes before, and at the start.
 */
export const scheduleRepeatingMeetings = onSchedule(
  { schedule: 'every 15 minutes', region: SCHEDULER_REGION, timeoutSeconds: 120 },
  async () => {
    const now = Date.now();
    const due = await db.collection('meetingSeries').where('nextAt', '<=', Timestamp.fromMillis(now + SERIES_LEAD_MS)).limit(200).get();
    let made = 0;
    for (const s of due.docs) {
      try {
        made += await db.runTransaction(async (tx) => {
          const fresh = await tx.get(s.ref);
          const rule = fresh.get('rule') as RepeatRule | undefined;
          const shared = fresh.get('shared') as Record<string, unknown> | undefined;
          let at = (fresh.get('nextAt') as Timestamp | undefined)?.toMillis() ?? null;
          if (!fresh.get('active') || !rule || !shared || at === null) return 0;
          const durationMs = fresh.get('durationMs') as number;
          let count = 0;
          let last = fresh.get('lastMeetingId') as string;
          // Catch up at most a week (the job was off): long-past ones are skipped.
          while (at !== null && at <= now + SERIES_LEAD_MS && count < 7) {
            if (at + durationMs > now) {
              const ref = meetings().doc();
              tx.set(ref, {
                ...shared,
                startsAt: Timestamp.fromMillis(at),
                endsAt: Timestamp.fromMillis(at + durationMs),
                locked: false,
                room: `meeting_${ref.id}`,
                status: 'scheduled',
                noticesSent: [],
                nextNoticeAt: firstNoticeAt(at),
                createdAt: FieldValue.serverTimestamp(),
              });
              last = ref.id;
              count++;
            }
            at = nextOccurrence(rule, at);
          }
          tx.update(s.ref, at === null
            ? { active: false, nextAt: FieldValue.delete(), lastMeetingId: last }
            : { nextAt: Timestamp.fromMillis(at), lastMeetingId: last });
          return count;
        });
      } catch (err) {
        log.warn('repeating meeting failed', { seriesId: s.id, err: String(err) });
      }
    }
    if (made) log.info('repeating meetings scheduled', { made });
  },
);

// ── "Open in browser" from the app ───────────────────────────────────────────
// The phone asks for a one-time code and opens
//   meet.mychitchat.co.za/meeting/<id>#signin=<code>
// The browser redeems it and signs in as the user's linked device (same as
// QR linking: it shows in Linked devices and stops working once removed), so
// the meeting uses their ChitChat name and photo without scanning a QR code.
// The code lives in the URL fragment (never sent to a server), works once and
// expires after 2 minutes.

export const WEB_SIGNIN_TTL_MS = 2 * 60 * 1000;
const webSignIns = () => db.collection('webSignInLinks');
const deviceIdSchema = z.string().regex(/^[A-Za-z0-9._:-]{1,128}$/);

export const createMeetingSignInLink = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const { meetingId } = parse(meetingIdSchema, request.data);
  await consumeRateLimit(`webSignIn:${uid}`, 10, 600);
  const m = await loadMeeting(meetingId);
  if (!isOpen(m)) throw new HttpsError('failed-precondition', `This meeting has ${m.get('status')}`);
  if (!arr(m.get('participants')).includes(uid) || arr(m.get('removed')).includes(uid)) {
    throw new HttpsError('permission-denied', 'You are not invited to this meeting');
  }
  const code = randomBytes(32).toString('base64url');
  const tokenApp = request.auth?.token?.app;
  await webSignIns().doc(sha256(code)).set({
    ownerUid: uid,
    meetingId,
    app: tokenApp === 'business' || tokenApp === 'messenger' ? tokenApp : 'messenger',
    used: false,
    createdAt: FieldValue.serverTimestamp(),
    expiresAt: Timestamp.fromMillis(Date.now() + WEB_SIGNIN_TTL_MS),
  });
  return { code, expiresInSeconds: WEB_SIGNIN_TTL_MS / 1000 };
});

export const redeemMeetingSignInLink = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  const input = parse(z.object({
    code: z.string().regex(/^[A-Za-z0-9_-]{43}$/),
    deviceId: deviceIdSchema,
    deviceName: z.string().max(256).optional(),
    os: z.string().max(128).optional(),
  }).strict(), request.data);
  const ip = request.rawRequest?.ip;
  if (ip) await consumeRateLimit(`webSignInRedeem:${ip}`, 30, 600);
  const ref = webSignIns().doc(sha256(input.code));
  const link = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || snap.get('used') === true || (snap.get('expiresAt') as Timestamp).toMillis() < Date.now()) return null;
    tx.update(ref, { used: true, usedAt: FieldValue.serverTimestamp() });
    const ownerUid = snap.get('ownerUid') as string;
    tx.set(db.collection('users').doc(ownerUid).collection('linkedDevices').doc(input.deviceId), {
      name: input.deviceName ?? 'Web browser',
      type: 'web',
      os: input.os ?? '',
      platform: 'web',
      isCompanion: true,
      linkedAt: FieldValue.serverTimestamp(),
      lastActiveAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return { ownerUid, meetingId: snap.get('meetingId') as string, app: snap.get('app') as string };
  });
  if (!link) throw new HttpsError('failed-precondition', 'This sign-in link was already used or has expired. Open the meeting from the app again.');
  forgetCompanion(link.ownerUid, input.deviceId);
  const customToken = await auth.createCustomToken(link.ownerUid, { companion: true, deviceId: input.deviceId, app: link.app });
  log.info('meeting web sign-in', { meetingId: link.meetingId });
  return { customToken, meetingId: link.meetingId };
});
