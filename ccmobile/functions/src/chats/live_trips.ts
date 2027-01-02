// ─── Live location trips: late and arrival alerts ────────────────────────────
// A live location with a destination (chats/{chatId}/live/{messageId} with
// `dest`, `eta`, `etaFirst`, written by the sharer's phone; live_location.dart)
// is a trip. ChitChat Alerts tells the chat when the sharer has not arrived by
// the first ETA (with the new ETA and the minutes added) and when they arrive.
//
// State per trip (server only): liveTripAlerts/{chatId}_{messageId}.
//   nextCheck   when the scheduler should look again (single-field query)
//   alerts      late alerts sent so far (max MAX_LATE_ALERTS)
//   lastEta     the ETA the last late alert announced
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { FIRESTORE_DATABASE_ID, REGION, SCHEDULER_REGION } from '../config/environment';
import { ALERTS_UID, postAlert } from '../auth/alerts_bot';
import { log } from '../utils/logger';
import { devicesFor, sendFcm } from '../notifications/notifications.service';

/** Not late until this long after the first ETA. */
const GRACE_MS = 2 * 60_000;
/** Another late alert only when the ETA slipped this much further. */
const STEP_MS = 5 * 60_000;
const MAX_LATE_ALERTS = 5;
/** When the phone has gone quiet past its ETA, assume this much longer. */
const SILENT_EXTRA_MS = 5 * 60_000;
const NEVER = Timestamp.fromMillis(Date.UTC(2100, 0, 1));
const TZ = 'Africa/Johannesburg';

interface LiveDoc {
  uid: string;
  until: Timestamp;
  stopped?: boolean;
  arrived?: boolean;
  arrivedAt?: Timestamp;
  dest?: { lat: number; lng: number; name?: string };
  eta?: Timestamp;
  etaFirst?: Timestamp;
    updatedAt?: Timestamp;
  remainM?: number;
  totalM?: number;
  mode?: string;
}

const trips = () => db.collection('liveTripAlerts');
const tripId = (chatId: string, messageId: string) => `${chatId}_${messageId}`;

function clock(ms: number): string {
  return new Date(ms).toLocaleTimeString('en-ZA', { hour: '2-digit', minute: '2-digit', hour12: false, timeZone: TZ });
}

function minutes(ms: number): number {
  return Math.max(1, Math.round(ms / 60_000));
}

async function nameOf(uid: string): Promise<string> {
  const s = await db.collection('users').doc(uid).get();
  return (s.get('displayName') as string | undefined)?.trim() || 'Your contact';
}

/** Everyone in the chat except the sharer and system accounts. */
async function viewersOf(chatId: string, sharer: string): Promise<{ uids: string[]; title: string | null }> {
  const chat = await db.collection('chats').doc(chatId).get();
  const members = (chat.get('members') as string[] | undefined) ?? [];
  return {
    uids: members.filter((u) => u !== sharer && u !== ALERTS_UID && !u.startsWith('chitchat_')),
    title: chat.get('type') === 'group' ? ((chat.get('title') as string | undefined) ?? null) : null,
  };
}

async function alertAll(uids: string[], text: string): Promise<void> {
  await Promise.all(uids.map((u) => postAlert(u, text).catch((err) => log.warn('trip alert failed', { err: String(err) }))));
}

/** Arrived: tell the chat, on time or how late. */
async function sendArrival(chatId: string, live: LiveDoc): Promise<void> {
  const dest = live.dest?.name || 'their destination';
  const at = (live.arrivedAt ?? Timestamp.now()).toMillis();
  const first = live.etaFirst?.toMillis();
  const late = first ? Math.round((at - first) / 60_000) : 0;
  const when = late >= 2 ? `${late} min later than expected` : 'on time';
  const [name, { uids }] = await Promise.all([nameOf(live.uid), viewersOf(chatId, live.uid)]);
  await alertAll(uids, `✅ ${name} arrived at ${dest} at ${clock(at)} (${when}).`);
}

/**
 * Late check: past the first ETA (+ grace), not arrived, still sharing.
 * Sends at most one alert per call; the transaction stops duplicates when
 * the trigger and the scheduler look at the same time.
 */
const isEnded = (live: LiveDoc, now: number) =>
  live.stopped === true || live.arrived === true || live.until.toMillis() <= now;

/** [isNew]: the first write of this trip (creates the scheduler's state). */
async function checkLate(chatId: string, messageId: string, live: LiveDoc, isNew = false): Promise<void> {
  const ref = trips().doc(tripId(chatId, messageId));
  const now = Date.now();
  const first = live.etaFirst?.toMillis();
  if (!live.dest || !first) return;
  if (isEnded(live, now)) {
    await ref.set({ nextCheck: NEVER, active: false }, { merge: true });
    return;
  }
  const dueAt = first + GRACE_MS;
  if (now < dueAt) {
    // Once per trip, so the scheduler finds it when it is due.
    if (isNew) {
      await ref.set({ chatId, messageId, uid: live.uid, active: true, alerts: 0, nextCheck: Timestamp.fromMillis(dueAt) }, { merge: true });
    }
    return;
  }
  // The phone keeps `eta` current; if it is already behind us the phone went
  // quiet, so assume a few more minutes.
  const reported = live.eta?.toMillis() ?? first;
  const newEta = reported > now ? reported : now + SILENT_EXTRA_MS;

  const send = await db.runTransaction(async (tx) => {
    const s = await tx.get(ref);
    const alerts = (s.get('alerts') as number | undefined) ?? 0;
    const lastEta = (s.get('lastEta') as Timestamp | undefined)?.toMillis() ?? null;
    if (alerts >= MAX_LATE_ALERTS) {
      tx.set(ref, { nextCheck: NEVER }, { merge: true });
      return false;
    }
    if (lastEta !== null && newEta - lastEta < STEP_MS) return false;
    tx.set(ref, {
      chatId, messageId, uid: live.uid, active: true,
      alerts: alerts + 1,
      lastEta: Timestamp.fromMillis(newEta),
      nextCheck: Timestamp.fromMillis(now + 3 * 60_000),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
    return true;
  });
  if (!send) return;

  const dest = live.dest.name || 'their destination';
  const more = minutes(newEta - now);
  const lateBy = minutes(newEta - first);
  const [name, { uids, title }] = await Promise.all([nameOf(live.uid), viewersOf(chatId, live.uid)]);
  await alertAll(
    uids,
    `⏰ ${name} hasn't arrived at ${dest} yet.\n` +
      `Expected at ${clock(first)}. About ${more} more min, so the new arrival time is ${clock(newEta)} (+${lateBy} min).`,
  );
  await postAlert(
    live.uid,
    `⏰ You haven't reached ${dest} by ${clock(first)}.\n` +
      `${lateBy} minutes were added to your arrival time. The new time, ${clock(newEta)}, was shared with ${title ?? 'the chat'}.`,
  ).catch((err) => log.warn('trip alert to sharer failed', { err: String(err) }));
  log.info('trip late alert', { chatId, lateBy });
}

/**
 * users/{uid}/activeTrips/{chatId}_{messageId} for everyone in the chat, so
 * the app can show live locations and trips on every screen (the trip strip)
 * without opening the chat. Written only when a share starts, its ETA moves
 * by a minute or more, or it ends; the position itself stays in the live doc.
 */
async function mirror(chatId: string, messageId: string, before: LiveDoc | undefined, after: LiveDoc | undefined): Promise<void> {
  const now = Date.now();
  const endedNow = !after || isEnded(after, now);
  const wasActive = !!before && !isEnded(before, now);
  if (endedNow && !wasActive) return;
  if (!endedNow && before && wasActive) {
    const moved = (a?: Timestamp, b?: Timestamp) => (a?.toMillis() ?? 0) !== (b?.toMillis() ?? 0) &&
      Math.abs((a?.toMillis() ?? 0) - (b?.toMillis() ?? 0)) >= 60_000;
    if (!moved(after!.eta, before.eta) && !!after!.dest === !!before.dest) return;
  }
  const chat = await db.collection('chats').doc(chatId).get();
  const members = ((chat.get('members') as string[] | undefined) ?? []).filter((u) => u !== ALERTS_UID && !u.startsWith('chitchat_'));
  const id = tripId(chatId, messageId);
  const batch = db.batch();
  for (const uid of members) {
    const ref = db.collection('users').doc(uid).collection('activeTrips').doc(id);
    if (endedNow) {
      batch.delete(ref);
    } else {
      batch.set(ref, {
        chatId,
        messageId,
        sharerUid: after!.uid,
        destName: after!.dest?.name ?? null,
        until: after!.until,
        eta: after!.eta ?? null,
        etaFirst: after!.etaFirst ?? null,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
    }
  }
  await batch.commit();
}

const progressOf = (l?: LiveDoc): number => {
  if (!l) return 0;
  if (l.arrived) return 100;
  if (!l.totalM || l.remainM === undefined || l.totalM <= 0) return 0;
  return Math.max(0, Math.min(100, Math.round((1 - l.remainM / l.totalM) * 100)));
};

/**
 * Android viewers: a data push that draws / updates the ongoing lock-screen
 * trip notification (trip_notifications.dart). Sent when the trip starts,
 * every 5 % of progress, when the ETA moves a minute, on arrival and at the
 * end, about 20 small pushes a trip. iOS uses a Live Activity instead.
 */
async function pushTrip(chatId: string, messageId: string, before: LiveDoc | undefined, after: LiveDoc | undefined): Promise<void> {
  const trip = after?.dest ? after : before?.dest ? before : undefined;
  if (!trip) return;
  const now = Date.now();
  const state = after?.arrived ? 'arrived' : !after || isEnded(after, now) ? 'ended' : 'active';
  const beforeState = !before ? null : before.arrived ? 'arrived' : isEnded(before, now) ? 'ended' : 'active';
  if (state !== 'active' && beforeState === state) return;
  if (state === 'active' && beforeState === 'active') {
    const step = (l?: LiveDoc) => Math.floor(progressOf(l) / 5);
    const etaMoved = Math.abs((after!.eta?.toMillis() ?? 0) - (before!.eta?.toMillis() ?? 0)) >= 60_000;
    if (step(after) === step(before) && !etaMoved) return;
  }
  const { uids } = await viewersOf(chatId, trip.uid);
  const devices = (await devicesFor(uids)).filter((d) => d.platform === 'android');
  if (!devices.length) return;
  const l = after ?? trip;
  const data: Record<string, string> = {
    type: 'trip',
    chatId,
    messageId,
    state,
    who: await nameOf(trip.uid),
    destName: trip.dest?.name ?? 'their destination',
    progress: String(progressOf(l)),
    mode: l.mode === 'foot' ? 'foot' : 'car',
    ...(l.eta ? { eta: String(l.eta.toMillis()) } : {}),
    ...(l.etaFirst ? { etaFirst: String(l.etaFirst.toMillis()) } : {}),
    ...(l.remainM !== undefined ? { remainM: String(Math.round(l.remainM)) } : {}),
  };
  await sendFcm(devices, () => ({ data, android: { priority: 'high', ttl: 10 * 60_000 } }));
}

export const onLiveTripWritten = onDocumentWritten(
  { database: FIRESTORE_DATABASE_ID, document: 'chats/{chatId}/live/{messageId}', region: REGION, retry: false },
  async (event) => {
    const before = event.data?.before.data() as LiveDoc | undefined;
    const after = event.data?.after.data() as LiveDoc | undefined;
    const { chatId, messageId } = event.params;
        await Promise.all([
      mirror(chatId, messageId, before, after).catch((err) => log.warn('trip mirror failed', { chatId, err: String(err) })),
      pushTrip(chatId, messageId, before, after).catch((err) => log.warn('trip push failed', { chatId, err: String(err) })),
    ]);
    if (!after?.dest) return;
    if (after.arrived === true && before?.arrived !== true) {
      await sendArrival(chatId, after);
      await trips().doc(tripId(chatId, messageId)).set({ nextCheck: NEVER, active: false }, { merge: true });
      return;
    }
    const now = Date.now();
    if (isEnded(after, now)) {
      // Only when it just ended, not on every later write.
      if (before && !isEnded(before, now)) await checkLate(chatId, messageId, after);
      return;
    }
    await checkLate(chatId, messageId, after, !before?.dest);
  },
);

/** Trips whose phone went quiet still get their late alert. */
export const liveTripChecks = onSchedule(
  { schedule: 'every 2 minutes', region: SCHEDULER_REGION, timeoutSeconds: 120 },
  async () => {
    const due = await trips().where('nextCheck', '<=', Timestamp.now()).limit(100).get();
    for (const d of due.docs) {
      const chatId = d.get('chatId') as string | undefined;
      const messageId = d.get('messageId') as string | undefined;
      if (!chatId || !messageId) {
        await d.ref.set({ nextCheck: NEVER }, { merge: true });
        continue;
      }
      const live = await db.collection('chats').doc(chatId).collection('live').doc(messageId).get();
      if (!live.exists) {
        await d.ref.set({ nextCheck: NEVER, active: false }, { merge: true });
        continue;
      }
      await checkLate(chatId, messageId, live.data() as LiveDoc).catch((err) =>
        log.warn('trip check failed', { chatId, err: String(err) }));
    }
  },
);
