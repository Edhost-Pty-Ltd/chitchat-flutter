// ─── Status: counters, poll results, answers, scheduled posting ──────────────
// Viewers write only their own docs under statuses/{id} (firestore.rules):
// views, reactions, pollVotes, answers, linkTaps. These triggers keep the
// numbers the app shows: `pollCounts` on the status (every viewer sees live
// results without reading other people's votes) and statuses/{id}/meta/stats
// (owner only: Insights). publishScheduledStatuses posts "Post later" items.
import { onDocumentCreated, onDocumentWritten } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { FieldPath, FieldValue, Timestamp } from 'firebase-admin/firestore';
import { bucket, db } from '../config/firebase_admin';
import { APNS_KEY_P8, FIRESTORE_DATABASE_ID, REGION, SCHEDULER_REGION } from '../config/environment';
import { devicesFor, senderFields, sendFcm, sendIosAlert } from '../notifications/notifications.service';
import { log } from '../utils/logger';

export const STATUS_LIFETIME_MS = 24 * 3600 * 1000;

export type StatKey = 'views' | 'reactions' | 'replies' | 'linkTaps' | 'votes' | 'answers';

/** Add [by] to one counter in statuses/{id}/meta/stats (created on first use). */
export async function bumpStat(statusId: string, key: StatKey, by = 1): Promise<void> {
  if (by === 0) return;
  await db.doc(`statuses/${statusId}/meta/stats`).set({ [key]: FieldValue.increment(by) }, { merge: true });
}

const opts = { database: FIRESTORE_DATABASE_ID, region: REGION, retry: false } as const;

export const onStatusViewCreated = onDocumentCreated(
  { ...opts, document: 'statuses/{statusId}/views/{viewerUid}' },
  async (event) => {
    await bumpStat(event.params.statusId, 'views');
  },
);

export const onStatusReactionCounted = onDocumentWritten(
  { ...opts, document: 'statuses/{statusId}/reactions/{uid}' },
  async (event) => {
    const before = event.data?.before.exists ?? false;
    const after = event.data?.after.exists ?? false;
    if (before !== after) await bumpStat(event.params.statusId, 'reactions', after ? 1 : -1);
  },
);

/** One vote per person (the rules never let it change): count it on the status. */
export const onStatusPollVote = onDocumentCreated(
  { ...opts, document: 'statuses/{statusId}/pollVotes/{voterUid}' },
  async (event) => {
    const vote = event.data?.data() as { stickerId?: unknown; option?: unknown } | undefined;
    if (!vote || typeof vote.stickerId !== 'string' || typeof vote.option !== 'number') return;
    const ref = db.doc(`statuses/${event.params.statusId}`);
    try {
      // FieldPath keeps odd sticker ids from being read as nested paths.
      await ref.update(new FieldPath('pollCounts', vote.stickerId, String(vote.option)), FieldValue.increment(1));
    } catch (err) {
      log.warn('poll count failed', { id: event.params.statusId, err: String(err) });
      return;
    }
    await bumpStat(event.params.statusId, 'votes');
  },
);

/** A viewer's answer to a question sticker: counted, and the owner is told. */
export const onStatusAnswer = onDocumentWritten(
  { ...opts, document: 'statuses/{statusId}/answers/{uid}', secrets: [APNS_KEY_P8] },
  async (event) => {
    const after = event.data?.after;
    if (!after?.exists) return;
    const isNew = !event.data?.before.exists;
    if (isNew) await bumpStat(event.params.statusId, 'answers');
    if (!isNew) return;
    const status = await db.doc(`statuses/${event.params.statusId}`).get();
    const ownerId = status.get('ownerId') as string | undefined;
    if (!ownerId || ownerId === event.params.uid) return;
    const settings = await db.doc(`users/${ownerId}/private/settings`).get();
    if (settings.get('notifications.statusReactions') === false) return;
    const user = await db.doc(`users/${event.params.uid}`).get();
    const name = (user.get('displayName') as string | undefined) ?? 'Someone';
    const devices = await devicesFor([ownerId]);
    const body = 'Answered your question on your status';
    const data = { type: 'status_answer', statusId: event.params.statusId };
    await Promise.all([
      sendFcm(devices.filter((d) => !(d.platform === 'ios' && d.apnsToken)), () => ({
        notification: { title: name, body },
        data,
        android: { notification: { channelId: 'status', tag: `status-answer-${event.params.statusId}` } },
      })),
      sendIosAlert(devices, { title: name, body, data: { ...data, ...(await senderFields(user)) } }),
    ]).catch(() => undefined);
  },
);

/** Link sticker taps: the owner's Insights count every tap (taps goes up by one each time). */
export const onStatusLinkTap = onDocumentWritten(
  { ...opts, document: 'statuses/{statusId}/linkTaps/{uid}' },
  async (event) => {
    const after = event.data?.after;
    if (!after?.exists) return;
    const prev = (event.data?.before.get('taps') as number | undefined) ?? 0;
    const next = (after.get('taps') as number | undefined) ?? 0;
    if (next > prev) await bumpStat(event.params.statusId, 'linkTaps', next - prev);
  },
);

// ── Scheduled statuses ──

/** Fields copied from users/{uid}/scheduledStatuses/{id} to the status. */
const COPY_FIELDS = [
  'ownerId', 'ownerName', 'type', 'text', 'mediaPath', 'thumbPath', 'overlayPath', 'caption', 'backgroundColor', 'textColor',
  'durationMs', 'muted', 'mentions', 'mentionNames', 'audience', 'allowReshare', 'interactives',
  'audioPath', 'audioName', 'audioStartMs', 'audioMs',
] as const;

/**
 * Post the scheduled statuses that are due at [now]. The viewer list was
 * worked out on the phone when the status was scheduled (contacts live
 * there); for a Close friends status it is cut down to the list as it is now,
 * so someone removed since then does not see it. The status lives 24 h from
 * posting. Safe to repeat: the status id is the schedule id.
 */
export async function publishDueStatuses(now: Timestamp = Timestamp.now(), limit = 200): Promise<{ posted: number; dropped: number }> {
  const due = await db.collectionGroup('scheduledStatuses').where('publishAt', '<=', now).limit(limit).get();
  let posted = 0;
  let dropped = 0;
  for (const doc of due.docs) {
    const d = doc.data();
    const uid = doc.ref.parent.parent?.id;
    try {
      if (!uid || d.ownerId !== uid) throw new Error('schedule without owner');
      let viewers = Array.isArray(d.viewers) ? (d.viewers as string[]) : [];
      if (d.closeFriends === true) {
        const cf = ((await db.doc(`users/${uid}/private/closeFriends`).get()).get('uids') as string[] | undefined) ?? [];
        const set = new Set(cf);
        viewers = viewers.filter((v) => set.has(v));
      }
      const status: Record<string, unknown> = {};
      for (const k of COPY_FIELDS) if (d[k] !== undefined && d[k] !== null) status[k] = d[k];
      status.viewers = viewers.slice(0, 5000);
      if (d.closeFriends === true) status.closeFriends = true;
      status.createdAt = FieldValue.serverTimestamp();
      status.expiresAt = Timestamp.fromMillis(now.toMillis() + STATUS_LIFETIME_MS);
      status.scheduledFor = d.publishAt;
      await db.doc(`statuses/${doc.id}`).create(status);
      posted++;
    } catch (err) {
      const already = (err as { code?: number }).code === 6; // ALREADY_EXISTS: posted before, only the cleanup failed
      if (!already) {
        log.warn('scheduled status dropped', { id: doc.id, err: String(err) });
        dropped++;
        // Nothing will use the uploaded files now.
        await Promise.all(
          [d.mediaPath, d.thumbPath, d.overlayPath, d.audioPath]
            .filter((p): p is string => typeof p === 'string' && p.length > 0)
            .map((p) => bucket().file(p).delete({ ignoreNotFound: true }).catch(() => undefined)),
        );
      }
    }
    await doc.ref.delete();
  }
  return { posted, dropped };
}

/** Every minute: post due "Post later" statuses. */
export const publishScheduledStatuses = onSchedule(
  { schedule: '* * * * *', region: SCHEDULER_REGION, timeoutSeconds: 120 },
  async () => {
    const r = await publishDueStatuses();
    if (r.posted || r.dropped) log.info('scheduled statuses', r);
  },
);
