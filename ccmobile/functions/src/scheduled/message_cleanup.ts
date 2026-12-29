// ─── Retention jobs (mirror react-native/server/src/jobs/scheduler.ts) ───────
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { bucket, db } from '../config/firebase_admin';
import { MESSAGE_TTL_HOURS, SCHEDULER_REGION } from '../config/environment';
import { log } from '../utils/logger';
import { deleteExpiredMessages } from '../messages/disappearing';

async function deleteMedia(paths: (string | null | undefined)[]): Promise<void> {
  await Promise.all(
    paths.filter((p): p is string => !!p).map((p) => bucket().file(p).delete({ ignoreNotFound: true }).catch(() => undefined)),
  );
}

/** Daily: messages older than MESSAGE_TTL_HOURS (default 72 h) and their media. */
export const cleanupExpiredMessages = onSchedule(
  { schedule: '0 3 * * *', timeZone: 'Africa/Johannesburg', region: SCHEDULER_REGION, timeoutSeconds: 540 },
  async () => {
    const cutoff = Timestamp.fromMillis(Date.now() - MESSAGE_TTL_HOURS.value() * 3600 * 1000);
    let total = 0;
    for (let round = 0; round < 20; round++) {
      const snap = await db.collectionGroup('messages').where('createdAt', '<', cutoff).limit(400).get();
      if (snap.empty) break;
      const writer = db.bulkWriter();
      const media: (string | undefined)[] = [];
      for (const doc of snap.docs) {
        media.push(doc.get('media.path'), doc.get('media.thumbPath'));
        void writer.delete(doc.ref);
      }
      await writer.close();
      await deleteMedia(media);
      total += snap.size;
    }
    log.info('expired messages deleted', { total });
  },
);

/** Every 15 min: messages whose chat timer (expiresAt) has run out, with their votes and media. */
export const cleanupDisappearingMessages = onSchedule(
  { schedule: '*/15 * * * *', region: SCHEDULER_REGION, timeoutSeconds: 540 },
  async () => {
    await deleteExpiredMessages();
  },
);
/** How long expired statuses stay in their owner's Status archive. */
const ARCHIVE_DAYS = 30;

/** Fields copied from statuses/{id} into users/{owner}/statusArchive/{id}. */
const ARCHIVE_FIELDS = [
  'ownerId', 'ownerName', 'type', 'text', 'mediaPath', 'thumbPath', 'overlayPath', 'caption',
  'backgroundColor', 'textColor', 'durationMs', 'muted', 'mentionNames', 'audience', 'createdAt', 'expiresAt', 'resharedFrom',
  'closeFriends', 'interactives', 'audioPath', 'audioName', 'audioStartMs', 'audioMs', 'pollCounts',
] as const;

/**
 * Hourly: expired statuses move to their owner's Status archive (owner-only,
 * media kept) with their view count, and archive entries older than 30 days
 * are deleted with their media. Views/reactions subcollections are dropped.
 */
export const cleanupExpiredStatuses = onSchedule({ schedule: '0 * * * *', region: SCHEDULER_REGION, timeoutSeconds: 300 }, async () => {
  const now = Timestamp.now();
  const purgeAt = Timestamp.fromMillis(now.toMillis() + ARCHIVE_DAYS * 24 * 3600 * 1000);
  const snap = await db.collection('statuses').where('expiresAt', '<=', now).limit(500).get();
  let archived = 0;
  for (const doc of snap.docs) {
    const data = doc.data();
    const owner = typeof data.ownerId === 'string' ? data.ownerId : '';
    try {
      if (!owner) throw new Error('status without owner');
      const views = (await doc.ref.collection('views').count().get()).data().count;
      // Insights numbers (views, reactions, replies, taps, votes, answers) are kept with it.
      const stats = (await doc.ref.collection('meta').doc('stats').get()).data() ?? {};
      const copy: Record<string, unknown> = { viewCount: views, archivedAt: now, purgeAt, stats: { ...stats, views }, audienceSize: Array.isArray(data.viewers) ? data.viewers.length : 0 };
      for (const k of ARCHIVE_FIELDS) if (data[k] !== undefined) copy[k] = data[k];
      await db.collection('users').doc(owner).collection('statusArchive').doc(doc.id).set(copy);
      archived++;
    } catch (err) {
      // Could not archive: fall back to deleting everything, as before.
      log.warn('status archive failed; deleting', { id: doc.id, err: String(err) });
      await deleteMedia([data.mediaPath, data.thumbPath, data.overlayPath, data.audioPath]);
    }
    await db.recursiveDelete(doc.ref);
  }
  if (!snap.empty) log.info('expired statuses archived', { count: snap.size, archived });

  const old = await db.collectionGroup('statusArchive').where('purgeAt', '<=', now).limit(500).get();
  for (const doc of old.docs) {
    await deleteMedia([doc.get('mediaPath'), doc.get('thumbPath'), doc.get('overlayPath'), doc.get('audioPath')]);
    await doc.ref.delete();
  }
  if (!old.empty) log.info('archived statuses purged', { count: old.size });
});

/** Every 30 min: calls stuck "live" for 3 h are ended; old OTP/rate-limit rows are purged. */
export const cleanupStaleRecords = onSchedule({ schedule: '*/30 * * * *', region: SCHEDULER_REGION }, async () => {
  const threeHoursAgo = Timestamp.fromMillis(Date.now() - 3 * 3600 * 1000);
  const stale = await db.collection('calls').where('status', 'in', ['ringing', 'accepted']).where('createdAt', '<', threeHoursAgo).limit(300).get();
  const writer = db.bulkWriter();
  stale.docs.forEach((d) => void writer.update(d.ref, { status: 'ended', endedAt: FieldValue.serverTimestamp(), endedBy: 'system' }));
  const now = Timestamp.now();
  for (const name of ['otpChallenges', 'rateLimits', 'deviceLinks', 'faceReceipts', 'webSignInLinks']) {
    const old = await db.collection(name).where('expiresAt', '<', now).limit(500).get();
    old.docs.forEach((d) => void writer.delete(d.ref));
  }
  await writer.close();
});
