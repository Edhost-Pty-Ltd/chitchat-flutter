// ─── Calls (1:1 over LiveKit) and meeting rooms ──────────────────────────────
// calls/{callId}: written only here; the two participants read it and react to
// its status (ringing -> accepted -> ended | rejected | missed | busy).
// Media goes through LiveKit; this module mints short-lived room tokens.
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { FieldValue, Timestamp, type DocumentSnapshot } from 'firebase-admin/firestore';
import { AccessToken } from 'livekit-server-sdk';
import { z } from 'zod';
import { db } from '../config/firebase_admin';
import {
  APNS_KEY_P8,
  CALL_RING_TIMEOUT_SECONDS,
  LIVEKIT_API_KEY,
  LIVEKIT_API_SECRET,
  LIVEKIT_URL,
  REGION,
  SCHEDULER_REGION,
} from '../config/environment';
import { parse, requireUid } from '../utils/validators';
import { firstNoticeAt } from '../calendar/calendar_bot';
import { devicesFor, sendFcm, sendVoip } from '../notifications/notifications.service';
import { directChatId, ensureDirectChat } from '../chats/chats.service';
import { log } from '../utils/logger';

type CallStatus = 'ringing' | 'accepted' | 'ended' | 'rejected' | 'missed' | 'busy';
type HistoryStatus = 'completed' | 'missed' | 'rejected' | 'busy' | 'no_answer';
const LIVE: CallStatus[] = ['ringing', 'accepted'];

interface Party { uid: string; displayName: string; photoPath: string | null; phoneNumber: string | null }

async function party(uid: string): Promise<Party> {
  const s = await db.collection('users').doc(uid).get();
  return {
    uid,
    displayName: (s.get('displayName') as string | undefined) ?? (s.get('phoneNumber') as string | undefined) ?? 'Someone',
    photoPath: s.get('privacyPublic.profilePhoto') === 'Nobody' ? null : ((s.get('photoPath') as string | undefined) ?? null),
    phoneNumber: (s.get('phoneNumber') as string | undefined) ?? null,
  };
}

async function liveCallsOf(uid: string, limit: number): Promise<DocumentSnapshot[]> {
  const cutoff = Timestamp.fromMillis(Date.now() - 3 * 3600 * 1000);
  const snap = await db.collection('calls')
    .where('participants', 'array-contains', uid)
    .where('status', 'in', LIVE)
    .where('createdAt', '>', cutoff)
    .limit(limit)
    .get();
  return snap.docs;
}

async function hasLiveCall(uid: string): Promise<boolean> {
  return (await liveCallsOf(uid, 1)).length > 0;
}

/**
 * Call waiting: someone on one answered call can still be rung (they can put
 * it on hold and answer, like a phone call). Busy only when they already
 * have two calls going, or a call that is still ringing.
 */
async function cannotTakeAnotherCall(uid: string): Promise<boolean> {
  const calls = await liveCallsOf(uid, 2);
  return calls.length >= 2 || calls.some((c) => c.get('status') === 'ringing');
}

async function recordHistory(call: DocumentSnapshot, outcome: 'answered' | 'no_answer' | 'rejected' | 'busy', durationSec: number | null): Promise<void> {
  const c = call.data()!;
  const map: Record<typeof outcome, [HistoryStatus, HistoryStatus]> = {
    answered: ['completed', 'completed'],
    rejected: ['rejected', 'rejected'],
    busy: ['busy', 'missed'],
    no_answer: ['no_answer', 'missed'],
  };
  const [callerStatus, calleeStatus] = map[outcome];
  const base = { callId: call.id, type: c.type, durationSec, createdAt: c.createdAt ?? FieldValue.serverTimestamp() };
  // Group calls (people added, or calls merged): everyone who was on it or
  // was rung for it gets the entry, listing the others ("A, B & C").
  const group = groupFields(c);
  const batch = db.batch();
  batch.set(db.doc(`users/${c.callerId}/callHistory/${call.id}`), {
    ...base, otherUid: c.calleeId, otherName: c.callee.displayName, otherPhotoPath: c.callee.photoPath,
    direction: 'outgoing', status: callerStatus, seen: true, ...group.of(c.callerId), ongoing: false,
  }, { merge: true });
  batch.set(db.doc(`users/${c.calleeId}/callHistory/${call.id}`), {
    ...base, otherUid: c.callerId, otherName: c.caller.displayName, otherPhotoPath: c.caller.photoPath,
    direction: 'incoming', status: calleeStatus, seen: calleeStatus !== 'missed', ...group.of(c.calleeId), ongoing: false,
  }, { merge: true });
  const extra = group.everyone.filter((u) => u !== c.callerId && u !== c.calleeId);
  const existing = extra.length === 0 ? [] : await db.getAll(...extra.map((u) => db.doc(`users/${u}/callHistory/${call.id}`)));
  extra.forEach((u, i) => {
    const took = group.joined.includes(u);
    const status: HistoryStatus = took ? 'completed' : ((existing[i].get('status') as HistoryStatus | undefined) ?? 'missed');
    batch.set(db.doc(`users/${u}/callHistory/${call.id}`), {
      ...base, otherUid: c.callerId, otherName: c.caller.displayName, otherPhotoPath: c.caller.photoPath,
      direction: 'incoming', status, ...group.of(u), ongoing: false,
      // A missed entry the person already saw stays seen.
      ...(existing[i].exists ? {} : { seen: status !== 'missed' }),
    }, { merge: true });
  });
  // The call bubble in their direct chat ("Missed voice call").
  const chatId = directChatId(c.callerId, c.calleeId);
  const chat = await db.collection('chats').doc(chatId).get();
  if (chat.exists) {
    batch.set(db.collection(`chats/${chatId}/messages`).doc(`call_${call.id}`), {
      senderId: c.callerId,
      type: 'call',
      text: null,
      call: { callId: call.id, callType: c.type, outcome, durationSec },
      createdAt: FieldValue.serverTimestamp(),
      deliveredTo: {},
      readBy: {},
      reactions: {},
    });
  }
  await batch.commit();
}

/**
 * Who a group call involved, for history: everyone on it, everyone who joined
 * or left, and everyone rung who missed it (missedBy). of(uid) is the
 * participant list and names to store for that person (empty for a 1:1 call).
 */
function groupFields(c: FirebaseFirestore.DocumentData) {
  const keys = (v: unknown) => Object.keys((v ?? {}) as Record<string, unknown>);
  const joined = keys(c.joinedAt);
  const everyone = [...new Set([c.callerId as string, c.calleeId as string, ...arr(c.participants), ...joined, ...keys(c.leftAt), ...keys(c.missedBy)])];
  const parties = (c.parties ?? {}) as Record<string, Party | undefined>;
  const nameOf = (u: string) => (u === c.callerId ? c.caller : u === c.calleeId ? c.callee : parties[u])?.displayName ?? 'Someone';
  const of = (me: string): Record<string, unknown> => {
    if (everyone.length <= 2) return {};
    const others = everyone.filter((u) => u !== me);
    return { participants: others, otherNames: Object.fromEntries(others.map((u) => [u, nameOf(u)])) };
  };
  return { everyone, joined, of };
}

/**
 * Someone added to a call missed it (stopped ringing) or declined, while the
 * call goes on: their history shows it at once, as ongoing, so they can join
 * from there (joinCall). recordHistory marks it over when the call ends.
 */
async function recordMissedInvites(ref: FirebaseFirestore.DocumentReference, uids: string[], status: HistoryStatus): Promise<void> {
  if (uids.length === 0) return;
  const call = await ref.get();
  const c = call.data();
  if (!c) return;
  const group = groupFields(c);
  const live = LIVE.includes(c.status as CallStatus);
  const batch = db.batch();
  for (const u of uids) {
    batch.set(db.doc(`users/${u}/callHistory/${call.id}`), {
      callId: call.id, type: c.type, durationSec: null, createdAt: c.createdAt ?? FieldValue.serverTimestamp(),
      otherUid: c.callerId, otherName: c.caller?.displayName ?? 'Someone', otherPhotoPath: c.caller?.photoPath ?? null,
      direction: 'incoming', status, seen: status !== 'missed', ...group.of(u), ongoing: live,
    }, { merge: true });
  }
  await batch.commit();
}

async function cancelRinging(calleeId: string, callId: string): Promise<void> {
  const devices = await devicesFor([calleeId]);
  // Include a notification object so OEM-restricted devices (Samsung, Xiaomi,
  // Huawei) wake up to dismiss the ringer. The app intercepts it via
  // flutter_callkit_incoming and calls endCall() without showing the notification.
  await sendFcm(devices.filter((d) => d.platform === 'android'), () => ({
    data: { type: 'call_cancelled', callId },
    notification: { title: 'Call ended', body: '' },
    android: {
      priority: 'high',
      ttl: 10_000,
      notification: { channelId: 'calls', priority: 'max', visibility: 'private', defaultSound: false, defaultVibrateTimings: false, vibrateTimingsMillis: [] },
    },
  })).catch(() => undefined);
  await sendVoip(devices, { type: 'call_cancelled', callId }, 10).catch(() => undefined);
}

/** Everyone on one call, the caller included (group calls). */
export const MAX_CALL_PARTICIPANTS = 30;

/** Push the incoming-call ringer to [uid]'s devices (startCall payload). */
async function ring(uid: string, payload: Record<string, string>): Promise<number> {
  const devices = await devicesFor([uid]);
  // Android: data-only push, high priority → flutter_callkit_incoming shows the
  // full-screen ringer in the background isolate (firebaseBackgroundHandler).
  // We also include a silent `notification` object so OEM battery managers
  // (Samsung, Xiaomi, Huawei, OnePlus) wake the app when it is killed; without
  // it those devices silently drop data-only pushes. The `notification` body is
  // empty so flutter_callkit_incoming's own full-screen UI takes over (it
  // intercepts the push before the system drawer shows it).
  const callerName = payload.callerName ?? 'Incoming call';
  const android = await sendFcm(devices.filter((d) => d.platform === 'android'), () => ({
    data: payload,
    notification: { title: callerName, body: 'Incoming call' },
    android: {
      priority: 'high',
      ttl: CALL_RING_TIMEOUT_SECONDS.value() * 1000,
      notification: {
        // channelId must match the channel the app creates for incoming calls.
        channelId: 'calls',
        // Setting priority to max ensures the full-screen intent fires on
        // devices that throttle high-priority data pushes.
        priority: 'max',
        // Suppress the visible notification — flutter_callkit_incoming shows
        // its own full-screen UI; we just need the wakeup.
        visibility: 'private',
        defaultSound: false,
        defaultVibrateTimings: false,
        vibrateTimingsMillis: [],
        sound: 'default',
      },
    },
  })).catch((err) => { log.warn('call FCM failed', { err: String(err) }); return 0; });
  // iOS: PushKit VoIP push → CallKit (works when the app is killed).
  const ios = await sendVoip(devices, payload, CALL_RING_TIMEOUT_SECONDS.value())
    .catch((err) => { log.warn('call VoIP failed', { err: String(err) }); return 0; });
  return android + ios;
}

const arr = (v: unknown): string[] => (Array.isArray(v) ? (v as string[]) : []);

/**
 * Who on a call doc is still only ringing: invitees in ringingFor, plus the
 * original callee while nobody has answered yet.
 */
function stillRinging(call: DocumentSnapshot): string[] {
  const ringing = arr(call.get('ringingFor'));
  const callee = call.get('calleeId') as string;
  const participants = arr(call.get('participants'));
  if (call.get('status') === 'ringing' && participants.includes(callee) && !ringing.includes(callee)) {
    return [callee, ...ringing];
  }
  return ringing;
}

const startSchema = z.object({
  callId: z.string().regex(/^[A-Za-z0-9_\-]{8,128}$/),
  calleeUid: z.string().min(1).max(128),
  type: z.enum(['audio', 'video']),
});

export const startCall = onCall(
  { region: REGION, secrets: [APNS_KEY_P8, LIVEKIT_URL] },
  async (request) => {
    const uid = await requireUid(request);
    const input = parse(startSchema, request.data);
    if (input.calleeUid === uid) throw new HttpsError('invalid-argument', 'You cannot call yourself');
    if (!LIVEKIT_URL.value()) throw new HttpsError('failed-precondition', 'Calls are not configured on the server');

    const [callee, blocked, peer] = await Promise.all([
      db.collection('users').doc(input.calleeUid).get(),
      db.doc(`users/${input.calleeUid}/blocked/${uid}`).get(),
      db.doc(`users/${input.calleeUid}/peers/${uid}`).get(),
    ]);
    if (!callee.exists) throw new HttpsError('not-found', 'This person is not on ChitChat');
    if (blocked.exists) throw new HttpsError('permission-denied', 'This call could not be placed');
    const callsPrivacy = callee.get('privacyPublic.calls') ?? 'Everyone';
    if (callsPrivacy === 'Nobody' || (callsPrivacy === 'Contacts' && !peer.exists)) {
      throw new HttpsError('permission-denied', 'This person does not accept calls from you');
    }

    const ref = db.collection('calls').doc(input.callId);
    if ((await ref.get()).exists) throw new HttpsError('already-exists', 'Call id already used');
    const [caller, calleeParty] = await Promise.all([party(uid), party(input.calleeUid)]);
    const room = `call_${input.callId}`;
    const busy = await cannotTakeAnotherCall(input.calleeUid);
    await ref.set({
      callerId: uid,
      calleeId: input.calleeUid,
      participants: [uid, input.calleeUid],
      type: input.type,
      status: busy ? 'busy' : 'ringing',
      room,
      caller,
      callee: calleeParty,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    if (busy) {
      await recordHistory(await ref.get(), 'busy', null);
      return { callId: input.callId, room, status: 'busy' };
    }

    const payload = {
      type: 'call', callId: input.callId, room, callType: input.type,
      callerId: uid, callerName: caller.displayName, callerPhone: caller.phoneNumber ?? '', callerPhotoPath: caller.photoPath ?? '',
    };
    // Push failures must not fail the call: an open app also rings from the
    // calls/{callId} listener.
    const notified = await ring(input.calleeUid, payload);
    log.info('call started', { callId: input.callId, notified });

    // iOS PushKit delivery is guaranteed by Apple: if any iOS device was
    // notified, the phone IS ringing. Write reachedAt immediately so the
    // caller sees "Ringing..." without waiting for the Dart ackCall.
    // The native Swift AckCallService also fires ackCall directly, but this
    // covers the case where the user has a fresh install (no cached auth token).
    const iosPushed = notified > 0 && (await devicesFor([input.calleeUid])).some((d) => d.platform === 'ios' && d.voipToken);
    if (iosPushed) {
      // Fire-and-forget: do not delay the response to the caller.
      ref.update({ reachedAt: FieldValue.serverTimestamp(), [`reachedBy.${input.calleeUid}`]: FieldValue.serverTimestamp() })
        .catch((err) => log.warn('speculativeReachedAt failed', { err: String(err) }));
    }

    return { callId: input.callId, room, status: 'ringing', notifiedDevices: notified };
  },
);

const callIdSchema = z.object({ callId: z.string().min(1).max(128) });

export const answerCall = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { callId } = parse(callIdSchema, request.data);
  const ref = db.collection('calls').doc(callId);
  await db.runTransaction(async (tx) => {
    const call = await tx.get(ref);
    if (!call.exists) throw new HttpsError('not-found', 'Call not found');
    const status = call.get('status') as CallStatus;
    const callee = call.get('calleeId') as string;
    const participants = arr(call.get('participants'));
    const ringing = arr(call.get('ringingFor'));
    const invited = ringing.includes(uid) && LIVE.includes(status);
    const primary = callee === uid && status === 'ringing' && participants.includes(uid);
    if (!participants.includes(uid)) throw new HttpsError('permission-denied', 'Not your call');
    if (!invited && !primary) throw new HttpsError('failed-precondition', `Call is ${status}`);
    const nextRinging = ringing.filter((u) => u !== uid);
    const update: Record<string, unknown> = {
      ringingFor: nextRinging,
      [`invitedAt.${uid}`]: FieldValue.delete(),
      [`joinedAt.${uid}`]: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (status === 'ringing') {
      update.status = 'accepted';
      update.answeredAt = FieldValue.serverTimestamp();
      // An invitee answered before the original callee: the callee keeps
      // ringing as an invitee, with the time the call started.
      if (!primary && participants.includes(callee) && !nextRinging.includes(callee)) {
        update.ringingFor = [...nextRinging, callee];
        update[`invitedAt.${callee}`] = call.get('createdAt') ?? Timestamp.now();
        update.ringingUntil = Timestamp.fromMillis(
          ((call.get('createdAt') as Timestamp | undefined)?.toMillis() ?? Date.now()) + CALL_RING_TIMEOUT_SECONDS.value() * 1000,
        );
      }
    }
    tx.update(ref, update);
  });
  return { ok: true };
});
/**
 * The callee's phone received the incoming call (the ringer is showing):
 * reachedBy.{uid} and, the first time, reachedAt. The caller's screen
 * shows "Ringing..." only from then on; before it, "Calling...". Only
 * someone still being rung on this call can acknowledge it, once.
 */
export const ackCall = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { callId } = parse(callIdSchema, request.data);
  const ref = db.collection('calls').doc(callId);
  await db.runTransaction(async (tx) => {
    const call = await tx.get(ref);
    if (!call.exists) throw new HttpsError('not-found', 'Call not found');
    if (!arr(call.get('participants')).includes(uid)) throw new HttpsError('permission-denied', 'Not your call');
    if (call.get(`reachedBy.${uid}`) || !stillRinging(call).includes(uid)) return;
    tx.update(ref, {
      [`reachedBy.${uid}`]: FieldValue.serverTimestamp(),
      ...(call.get('reachedAt') ? {} : { reachedAt: FieldValue.serverTimestamp() }),
    });
  });
  return { ok: true };
});

export const rejectCall = onCall({ region: REGION, secrets: [APNS_KEY_P8] }, async (request) => {
  const uid = await requireUid(request);
  const { callId } = parse(callIdSchema, request.data);
  const ref = db.collection('calls').doc(callId);
  const outcome = await db.runTransaction(async (tx) => {
    const call = await tx.get(ref);
    if (!call.exists) throw new HttpsError('not-found', 'Call not found');
    const participants = arr(call.get('participants'));
    if (!participants.includes(uid)) throw new HttpsError('permission-denied', 'Not your call');
    const pending = stillRinging(call);
    if (!pending.includes(uid)) return 'none' as const;
    const others = pending.filter((u) => u !== uid);
    if (call.get('status') === 'ringing' && others.length === 0) {
      // Nobody else is being rung and nobody answered: the call is declined.
      tx.update(ref, {
        status: 'rejected', ringingFor: [], ringingUntil: FieldValue.delete(),
        endedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp(),
      });
      return 'rejected' as const;
    }
    // One person of a group declined: the call goes on without them.
    tx.update(ref, {
      participants: participants.filter((u) => u !== uid),
      ringingFor: arr(call.get('ringingFor')).filter((u) => u !== uid),
      [`invitedAt.${uid}`]: FieldValue.delete(),
      [`missedBy.${uid}`]: true,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return 'declined' as const;
  });
  if (outcome === 'rejected') await recordHistory(await ref.get(), 'rejected', null);
  if (outcome === 'declined') await recordMissedInvites(ref, [uid], 'rejected');
  // Stop the ringer on the person's other devices.
  if (outcome !== 'none') await cancelRinging(uid, callId);
  return { ok: true };
});
const endSchema = z.object({ callId: z.string().min(1).max(128) });
/**
 * Hang up. In a group call (two or more others still connected) only the
 * caller of this function leaves; otherwise the call ends for everyone and any
 * ringing invitees stop ringing.
 */
export const endCall = onCall({ region: REGION, secrets: [APNS_KEY_P8] }, async (request) => {
  const uid = await requireUid(request);
  const { callId } = parse(endSchema, request.data);
  const ref = db.collection('calls').doc(callId);
  const result = await db.runTransaction(async (tx) => {
    const call = await tx.get(ref);
    if (!call.exists) throw new HttpsError('not-found', 'Call not found');
    const participants = arr(call.get('participants'));
    if (!participants.includes(uid)) throw new HttpsError('permission-denied', 'Not your call');
    const status = call.get('status') as CallStatus;
    if (!LIVE.includes(status)) return null;
    const pending = stillRinging(call);
    const connected = participants.filter((u) => u !== uid && !pending.includes(u));
    if (status === 'accepted' && connected.length >= 2) {
      tx.update(ref, {
        participants: participants.filter((u) => u !== uid),
        ringingFor: arr(call.get('ringingFor')).filter((u) => u !== uid),
        [`invitedAt.${uid}`]: FieldValue.delete(),
        [`leftAt.${uid}`]: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return { left: true as const, pending: pending.includes(uid) ? [uid] : [] };
    }
    const answeredAt = call.get('answeredAt') as Timestamp | undefined;
    const durationSec = answeredAt ? Math.max(1, Math.round((Date.now() - answeredAt.toMillis()) / 1000)) : null;
    tx.update(ref, {
      status: 'ended', endedAt: FieldValue.serverTimestamp(), endedBy: uid, durationSec,
      ringingFor: [], ringingUntil: FieldValue.delete(), updatedAt: FieldValue.serverTimestamp(),
    });
    return { left: false as const, answered: !!answeredAt, durationSec, pending: pending.filter((u) => u !== uid) };
  });
  if (result && !result.left) {
    await recordHistory(await ref.get(), result.answered ? 'answered' : 'no_answer', result.durationSec);
  }
  if (result) await Promise.all(result.pending.map((u) => cancelRinging(u, callId)));
  return { ok: true };
});
const holdSchema = z.object({ callId: z.string().min(1).max(128), held: z.boolean() });
/**
 * Put my side of an answered call on hold (another call answered, or a phone
 * call came in) or take it off hold. heldBy tells the others' apps that I
 * left the room on purpose: they show "On hold" and keep the call.
 */
export const holdCall = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { callId, held } = parse(holdSchema, request.data);
  const ref = db.collection('calls').doc(callId);
  await db.runTransaction(async (tx) => {
    const call = await tx.get(ref);
    if (!call.exists) throw new HttpsError('not-found', 'Call not found');
    if (!arr(call.get('participants')).includes(uid)) throw new HttpsError('permission-denied', 'Not your call');
    if (call.get('status') !== 'accepted') return;
    tx.update(ref, {
      [`heldBy.${uid}`]: held ? FieldValue.serverTimestamp() : FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { ok: true };
});

const mergeSchema = z.object({ callId: z.string().min(1).max(128), heldCallId: z.string().min(1).max(128) }).strict();
/**
 * Merge calls: the people on my call on hold join my active call (no ringing:
 * they are already talking to me) and the held call ends with mergedInto, so
 * their apps move to the active call's room by themselves.
 */
export const mergeCalls = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { callId, heldCallId } = parse(mergeSchema, request.data);
  if (callId === heldCallId) throw new HttpsError('invalid-argument', 'Pick two different calls');
  const activeRef = db.collection('calls').doc(callId);
  const heldRef = db.collection('calls').doc(heldCallId);
  const heldBefore = await heldRef.get();
  const joining = arr(heldBefore.get('participants')).filter((u) => u !== uid);
  const parties = Object.fromEntries(await Promise.all(joining.map(async (u) => [u, await party(u)] as const)));
  const result = await db.runTransaction(async (tx) => {
    const [active, held] = await Promise.all([tx.get(activeRef), tx.get(heldRef)]);
    if (!active.exists || !held.exists) throw new HttpsError('not-found', 'Call not found');
    const activeParticipants = arr(active.get('participants'));
    const heldParticipants = arr(held.get('participants'));
    if (!activeParticipants.includes(uid) || !heldParticipants.includes(uid)) {
      throw new HttpsError('permission-denied', 'Not your call');
    }
    if (active.get('status') !== 'accepted' || held.get('status') !== 'accepted') {
      throw new HttpsError('failed-precondition', 'Both calls must be answered to merge them');
    }
    const add = heldParticipants.filter((u) => u !== uid && !activeParticipants.includes(u));
    if (activeParticipants.length + add.length > MAX_CALL_PARTICIPANTS) {
      throw new HttpsError('resource-exhausted', `A call can have up to ${MAX_CALL_PARTICIPANTS} people`);
    }
    const activeUpdate: Record<string, unknown> = {
      participants: [...activeParticipants, ...add],
      updatedAt: FieldValue.serverTimestamp(),
    };
    for (const u of add) {
      activeUpdate[`parties.${u}`] = parties[u] ?? { uid: u, displayName: 'Someone', photoPath: null, phoneNumber: null };
      activeUpdate[`joinedAt.${u}`] = FieldValue.serverTimestamp();
    }
    tx.update(activeRef, activeUpdate);
    const answeredAt = held.get('answeredAt') as Timestamp | undefined;
    const durationSec = answeredAt ? Math.max(1, Math.round((Date.now() - answeredAt.toMillis()) / 1000)) : null;
    tx.update(heldRef, {
      status: 'ended', endedAt: FieldValue.serverTimestamp(), endedBy: uid, durationSec,
      mergedInto: callId, heldBy: FieldValue.delete(), ringingFor: [], updatedAt: FieldValue.serverTimestamp(),
    });
    return { added: add.length, durationSec };
  });
  // The held part shows in call history like any finished call.
  await recordHistory(await heldRef.get(), 'answered', result.durationSec);
  log.info('calls merged', { callId, heldCallId, added: result.added });
  return { ok: true, added: result.added };
});

/**
 * Join a call I was rung for and missed (or declined) while it is still
 * going, from my call history. No ringing: I am the one joining.
 */
export const joinCall = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { callId } = parse(callIdSchema, request.data);
  const ref = db.collection('calls').doc(callId);
  return db.runTransaction(async (tx) => {
    const call = await tx.get(ref);
    if (!call.exists) throw new HttpsError('not-found', 'Call not found');
    if (call.get('status') !== 'accepted') throw new HttpsError('failed-precondition', 'This call has ended');
    const participants = arr(call.get('participants'));
    const room = call.get('room') as string;
    const type = call.get('type') as string;
    if (participants.includes(uid)) return { room, type };
    const invited = call.get(`missedBy.${uid}`) === true || call.get(`parties.${uid}`) != null;
    if (!invited) throw new HttpsError('permission-denied', 'You were not invited to this call');
    if (participants.length >= MAX_CALL_PARTICIPANTS) {
      throw new HttpsError('resource-exhausted', `A call can have up to ${MAX_CALL_PARTICIPANTS} people`);
    }
    tx.update(ref, {
      participants: [...participants, uid],
      [`joinedAt.${uid}`]: FieldValue.serverTimestamp(),
      [`missedBy.${uid}`]: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return { room, type };
  });
});

const addSchema = z.object({ callId: z.string().min(1).max(128), calleeUid: z.string().min(1).max(128) });
/** Ring one more person into a live call (group call "Add participant"). */
export const addCallParticipant = onCall(
  { region: REGION, secrets: [APNS_KEY_P8] },
  async (request) => {
    const uid = await requireUid(request);
    const { callId, calleeUid } = parse(addSchema, request.data);
    if (calleeUid === uid) throw new HttpsError('invalid-argument', 'You are already on this call');
    const ref = db.collection('calls').doc(callId);
    const before = await ref.get();
    if (!before.exists) throw new HttpsError('not-found', 'Call not found');
    if (!arr(before.get('participants')).includes(uid)) throw new HttpsError('permission-denied', 'You are not on this call');
    if (arr(before.get('participants')).includes(calleeUid)) throw new HttpsError('already-exists', 'Already on this call');
    const [callee, blocked, peer] = await Promise.all([
      db.collection('users').doc(calleeUid).get(),
      db.doc(`users/${calleeUid}/blocked/${uid}`).get(),
      db.doc(`users/${calleeUid}/peers/${uid}`).get(),
    ]);
    if (!callee.exists) throw new HttpsError('not-found', 'This person is not on ChitChat');
    if (blocked.exists) throw new HttpsError('permission-denied', 'This person could not be added');
    const callsPrivacy = callee.get('privacyPublic.calls') ?? 'Everyone';
    if (callsPrivacy === 'Nobody' || (callsPrivacy === 'Contacts' && !peer.exists)) {
      throw new HttpsError('permission-denied', 'This person does not accept calls from you');
    }
    if (await hasLiveCall(calleeUid)) throw new HttpsError('failed-precondition', 'This person is on another call');
    const [inviter, invitee] = await Promise.all([party(uid), party(calleeUid)]);
    const now = Date.now();
    await db.runTransaction(async (tx) => {
      const call = await tx.get(ref);
      const participants = arr(call.get('participants'));
      if (!LIVE.includes(call.get('status'))) throw new HttpsError('failed-precondition', 'This call has ended');
      if (!participants.includes(uid)) throw new HttpsError('permission-denied', 'You are not on this call');
      if (participants.includes(calleeUid)) throw new HttpsError('already-exists', 'Already on this call');
      if (participants.length >= MAX_CALL_PARTICIPANTS) {
        throw new HttpsError('resource-exhausted', `A call can have up to ${MAX_CALL_PARTICIPANTS} people`);
      }
      tx.update(ref, {
        participants: [...participants, calleeUid],
        ringingFor: [...arr(call.get('ringingFor')), calleeUid],
        [`invitedAt.${calleeUid}`]: Timestamp.fromMillis(now),
        [`parties.${calleeUid}`]: invitee,
        ringingUntil: Timestamp.fromMillis(now + CALL_RING_TIMEOUT_SECONDS.value() * 1000),
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
    const notified = await ring(calleeUid, {
      type: 'call', callId, room: before.get('room') as string, callType: before.get('type') as string,
      callerId: uid, callerName: inviter.displayName, callerPhone: inviter.phoneNumber ?? '',
      callerPhotoPath: inviter.photoPath ?? '', group: 'true',
    });
    log.info('call participant added', { callId, notified });
    return { ok: true, notifiedDevices: notified };
  },
);
const tokenSchema = z.object({ room: z.string().regex(/^(call|meeting)_[A-Za-z0-9_\-]+$/) });

/** Short-lived LiveKit token for a room the caller is entitled to. */
export const liveKitToken = onCall(
  { region: REGION, secrets: [LIVEKIT_URL, LIVEKIT_API_KEY, LIVEKIT_API_SECRET] },
  async (request) => {
    const uid = await requireUid(request);
    const { room } = parse(tokenSchema, request.data);
    const key = LIVEKIT_API_KEY.value();
    const secret = LIVEKIT_API_SECRET.value();
    const url = LIVEKIT_URL.value();
    if (!key || !secret || !url) throw new HttpsError('failed-precondition', 'Calls are not configured on the server');

    if (room.startsWith('call_')) {
      const call = await db.collection('calls').doc(room.slice(5)).get();
      if (!call.exists || !(call.get('participants') as string[]).includes(uid) || !LIVE.includes(call.get('status'))) {
        throw new HttpsError('permission-denied', 'You are not on this call');
      }
    } else {
      const meeting = await db.collection('meetings').doc(room.slice(8)).get();
      if (!meeting.exists || !(meeting.get('participants') as string[]).includes(uid) || meeting.get('status') === 'ended') {
        throw new HttpsError('permission-denied', 'You are not invited to this meeting');
      }
    }
    const me = await party(uid);
    const token = new AccessToken(key, secret, { identity: uid, name: me.displayName, ttl: '1h' });
    token.addGrant({ roomJoin: true, room, canPublish: true, canSubscribe: true, canPublishData: true });
    return { token: await token.toJwt(), url, room };
  },
);

/** Ring timeout: unanswered calls become missed (RN: 60 s BullMQ job). */
export const expireRingingCalls = onSchedule(
  { schedule: 'every 1 minutes', region: SCHEDULER_REGION, secrets: [APNS_KEY_P8] },
  async () => {
    const cutoff = Timestamp.fromMillis(Date.now() - CALL_RING_TIMEOUT_SECONDS.value() * 1000);
    const stale = await db.collection('calls').where('status', '==', 'ringing').where('createdAt', '<', cutoff).limit(200).get();
    for (const doc of stale.docs) {
      const changed = await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        if (fresh.get('status') !== 'ringing') return false;
        tx.update(doc.ref, { status: 'missed', endedAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp() });
        return true;
      });
      if (!changed) continue;
      await recordHistory(await doc.ref.get(), 'no_answer', null);
      const ringing = new Set([doc.get('calleeId') as string, ...arr(doc.get('ringingFor'))]);
      await Promise.all([...ringing].map((u) => cancelRinging(u, doc.id)));
    }
    if (!stale.empty) log.info('expired ringing calls', { count: stale.size });

    // People added to a call who did not answer in time drop off it.
    const now = Date.now();
    const timeoutMs = CALL_RING_TIMEOUT_SECONDS.value() * 1000;
    const invites = await db.collection('calls').where('ringingUntil', '<', Timestamp.fromMillis(now)).limit(200).get();
    for (const doc of invites.docs) {
      const expired = await db.runTransaction(async (tx) => {
        const fresh = await tx.get(doc.ref);
        const ringing = arr(fresh.get('ringingFor'));
        if (!LIVE.includes(fresh.get('status'))) {
          tx.update(doc.ref, { ringingFor: [], ringingUntil: FieldValue.delete() });
          return ringing;
        }
        const invitedAt = (fresh.get('invitedAt') ?? {}) as Record<string, Timestamp>;
        const at = (u: string) => invitedAt[u]?.toMillis?.() ?? 0;
        const gone = ringing.filter((u) => at(u) + timeoutMs <= now);
        const left = ringing.filter((u) => !gone.includes(u));
        const update: Record<string, unknown> = {
          ringingFor: left,
          participants: arr(fresh.get('participants')).filter((u) => !gone.includes(u)),
          ringingUntil: left.length > 0
            ? Timestamp.fromMillis(Math.max(...left.map(at)) + timeoutMs)
            : FieldValue.delete(),
          updatedAt: FieldValue.serverTimestamp(),
        };
        for (const u of gone) {
          update[`invitedAt.${u}`] = FieldValue.delete();
          update[`missedBy.${u}`] = true;
        }
        tx.update(doc.ref, update);
        return gone;
      });
      await Promise.all(expired.map((u) => cancelRinging(u, doc.id)));
      await recordMissedInvites(doc.ref, expired, 'missed').catch((err) => log.warn('missed invite history failed', { err: String(err) }));
    }
    if (!invites.empty) log.info('expired call invites', { calls: invites.size });
  },
);

// ── Meetings (calendar) ──────────────────────────────────────────────────────
const meetingSchema = z.object({
  title: z.string().trim().min(1).max(200).default('Meeting'),
  participants: z.array(z.string().min(1).max(128)).min(1).max(100),
  startsAt: z.number().int(),
  endsAt: z.number().int(),
  type: z.enum(['online', 'in-person']).default('online'),
  reminders: z.array(z.number().int().min(0).max(10080)).max(6).default([60, 15]),
  location: z.object({ name: z.string().max(200), address: z.string().max(300).optional(), lat: z.number().optional(), lng: z.number().optional() }).optional(),
  notes: z.string().max(2000).optional(),
  /** Post the invitation card in this chat (a group) instead of each direct chat. */
  chatId: z.string().min(1).max(128).optional(),
});

export const createMeeting = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const input = parse(meetingSchema, request.data);
  if (input.endsAt <= input.startsAt) throw new HttpsError('invalid-argument', 'The meeting must end after it starts');
  const invitees = [...new Set(input.participants)].filter((p) => p !== uid);
  const blocks = await db.getAll(...invitees.map((p) => db.doc(`users/${p}/blocked/${uid}`)));
  const allowed = invitees.filter((_, i) => !blocks[i].exists);
  const ref = db.collection('meetings').doc();
  const organizer = await party(uid);
  await ref.set({
    title: input.title,
    organizerId: uid,
    organizerName: organizer.displayName,
    participants: [uid, ...allowed],
    startsAt: Timestamp.fromMillis(input.startsAt),
    endsAt: Timestamp.fromMillis(input.endsAt),
    type: input.type,
    reminders: input.reminders,
    location: input.location ?? null,
    notes: input.notes ?? '',
    room: `meeting_${ref.id}`,
    status: 'scheduled',
    // ChitChat Calendar messages before it starts (calendar_bot.ts).
    noticesSent: [],
    nextNoticeAt: firstNoticeAt(input.startsAt),
    createdAt: FieldValue.serverTimestamp(),
  });
  const card = {
    senderId: uid,
    type: 'meeting',
    text: null,
    meeting: { meetingId: ref.id, title: input.title, startsAt: input.startsAt, endsAt: input.endsAt, type: input.type, location: input.location ?? null },
    createdAt: FieldValue.serverTimestamp(),
    deliveredTo: {},
    readBy: {},
    reactions: {},
  };
  // A group call link / scheduled group call: one card in that group.
  if (input.chatId) {
    const chat = await db.collection('chats').doc(input.chatId).get();
    const members = (chat.get('members') as string[] | undefined) ?? [];
    if (!chat.exists || !members.includes(uid)) throw new HttpsError('permission-denied', 'You are not in this chat');
    await db.collection(`chats/${input.chatId}/messages`).add(card);
    return { meetingId: ref.id, invited: allowed.length };
  }
  // Invitation card in each invitee's direct chat (RN: sendMeetingInvites),
  // starting that chat if they never talked (they passed the privacy check).
  for (const p of allowed) {
    const chatId = await ensureDirectChat(uid, p);
    await db.collection(`chats/${chatId}/messages`).add({
      senderId: uid,
      type: 'meeting',
      text: null,
      meeting: {
        meetingId: ref.id, title: input.title, startsAt: input.startsAt, endsAt: input.endsAt, type: input.type,
        location: input.location ?? null, organizerId: uid, organizerName: organizer.displayName, people: allowed.length + 1,
      },
      createdAt: FieldValue.serverTimestamp(),
      deliveredTo: {},
      readBy: {},
      reactions: {},
    });
  }
  return { meetingId: ref.id, invited: allowed.length };
});

export const endMeeting = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { meetingId } = parse(z.object({ meetingId: z.string().min(1).max(128) }), request.data);
  const ref = db.collection('meetings').doc(meetingId);
  const m = await ref.get();
  if (!m.exists) throw new HttpsError('not-found', 'Meeting not found');
  if (m.get('organizerId') !== uid) throw new HttpsError('permission-denied', 'Only the organiser can end the meeting');
  await ref.update({ status: 'ended', endedAt: FieldValue.serverTimestamp() });
  return { ok: true };
});
