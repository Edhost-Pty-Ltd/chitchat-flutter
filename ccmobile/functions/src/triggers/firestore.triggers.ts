// ─── Status triggers ─────────────────────────────────────────────────────────
import { onDocumentCreated, onDocumentWritten } from 'firebase-functions/v2/firestore';
import { FieldValue } from 'firebase-admin/firestore';
import { auth, db } from '../config/firebase_admin';
import { FACE_SESSIONS_CLAIM } from '../auth/session_gate';
import { isFaceLoginExempt } from '../auth/auth.controller';
import { log } from '../utils/logger';
import { APNS_KEY_P8, FIRESTORE_DATABASE_ID, REGION } from '../config/environment';
import { devicesFor, senderFields, sendFcm, sendIosAlert } from '../notifications/notifications.service';

/** statuses/{id}/reactions/{uid}: tell the owner about a new like/emoji (RN: status-like push). */
export const onStatusReaction = onDocumentWritten(
  { database: FIRESTORE_DATABASE_ID, document: 'statuses/{statusId}/reactions/{uid}', region: REGION, retry: false, secrets: [APNS_KEY_P8] },
  async (event) => {
    const after = event.data?.after.data() as { emoji?: string | null; liked?: boolean } | undefined;
    const before = event.data?.before.data() as { emoji?: string | null; liked?: boolean } | undefined;
    if (!after) return;
    const changed = after.emoji !== before?.emoji || (after.liked && !before?.liked);
    if (!changed || (!after.emoji && !after.liked)) return;
    const status = await db.collection('statuses').doc(event.params.statusId).get();
    const ownerId = status.get('ownerId') as string | undefined;
    if (!ownerId || ownerId === event.params.uid) return;
    const settings = await db.doc(`users/${ownerId}/private/settings`).get();
    if (settings.get('notifications.statusReactions') === false) return;
    const reactor = await db.collection('users').doc(event.params.uid).get();
    const name = (reactor.get('displayName') as string | undefined) ?? 'Someone';
    const devices = await devicesFor([ownerId]);
    const body = `Reacted ${after.emoji ?? '❤️'} to your status`;
    const data = { type: 'status_reaction', statusId: event.params.statusId };
    await Promise.all([
      sendFcm(devices.filter((d) => !(d.platform === 'ios' && d.apnsToken)), () => ({
        notification: { title: name, body },
        data,
        android: { notification: { channelId: 'status', tag: `status-${event.params.statusId}` } },
      })),
      sendIosAlert(devices, { title: name, body, data: { ...data, ...(await senderFields(reactor)) } }),
    ]).catch(() => undefined);
  },
);

/**
 * A new status: people who chose "Get notifications" for its owner
 * (users/{owner}/statusSubscribers/{uid}) hear about it, if they are among
 * its viewers and have not hidden the owner's updates.
 */
async function notifyStatusSubscribers(statusId: string, status: Record<string, unknown>): Promise<void> {
  const ownerId = status.ownerId as string | undefined;
  if (!ownerId) return;
  const subs = await db.collection(`users/${ownerId}/statusSubscribers`).select().limit(500).get();
  if (subs.empty) return;
  const viewers = new Set((status.viewers as string[] | undefined) ?? []);
  const candidates = subs.docs.map((d) => d.id).filter((u) => u !== ownerId && viewers.has(u));
  if (candidates.length === 0) return;
  const muted = await db.getAll(...candidates.map((u) => db.doc(`users/${u}/statusMutes/${ownerId}`)));
  const targets = candidates.filter((_, i) => !muted[i].exists);
  if (targets.length === 0) return;
  const owner = await db.collection('users').doc(ownerId).get();
  const name = (owner.get('displayName') as string | undefined) ?? 'Someone';
  const devices = await devicesFor(targets);
  const body = 'Posted a status update';
  const data = { type: 'status_posted', statusId, ownerId };
  await Promise.all([
    sendFcm(devices.filter((d) => !(d.platform === 'ios' && d.apnsToken)), () => ({
      notification: { title: name, body },
      data,
      android: { notification: { channelId: 'status', tag: `status-new-${ownerId}` } },
    })),
    sendIosAlert(devices, { title: name, body, data: { ...data, ...(await senderFields(owner)) } }),
  ]).catch(() => undefined);
}

/**
 * statuses/{id} created with resharedFrom: someone reshared a status. Only
 * counts when the original allows resharing and they could see it. The owner
 * gets "Name reshared your status" and the repeat icon in their viewers list
 * (statuses/{original}/reshares/{uid}).
 */
export const onStatusReshared = onDocumentCreated(
  { database: FIRESTORE_DATABASE_ID, document: 'statuses/{statusId}', region: REGION, retry: false, secrets: [APNS_KEY_P8] },
  async (event) => {
    const status = event.data?.data() as { ownerId?: string; resharedFrom?: unknown } | undefined;
    // Any new status: "Get notifications" subscribers.
    if (status) {
      await notifyStatusSubscribers(event.params.statusId, status as Record<string, unknown>)
        .catch((err) => log.warn('status subscribers failed', { err: String(err) }));
    }
    const from = status?.resharedFrom;
    const resharerId = status?.ownerId;
    if (typeof from !== 'string' || !from || !resharerId) return;
    const original = await db.collection('statuses').doc(from).get();
    const ownerId = original.get('ownerId') as string | undefined;
    if (!original.exists || !ownerId || ownerId === resharerId) return;
    const viewers = (original.get('viewers') as string[] | undefined) ?? [];
    if (original.get('allowReshare') !== true || !viewers.includes(resharerId)) {
      log.warn('reshare not allowed, owner not told', { statusId: event.params.statusId });
      return;
    }
    const resharer = await db.collection('users').doc(resharerId).get();
    const name = (resharer.get('displayName') as string | undefined) ?? 'Someone';
    await original.ref.collection('reshares').doc(resharerId).set(
      { at: FieldValue.serverTimestamp(), statusId: event.params.statusId, name },
      { merge: true },
    );
    const settings = await db.doc(`users/${ownerId}/private/settings`).get();
    if (settings.get('notifications.statusReactions') === false) return;
    const devices = await devicesFor([ownerId]);
    const body = 'Reshared your status';
    const data = { type: 'status_reshare', statusId: from };
    await Promise.all([
      sendFcm(devices.filter((d) => !(d.platform === 'ios' && d.apnsToken)), () => ({
        notification: { title: name, body },
        data,
        android: { notification: { channelId: 'status', tag: `status-reshare-${from}` } },
      })),
      sendIosAlert(devices, { title: name, body, data: { ...data, ...(await senderFields(resharer)) } }),
    ]).catch(() => undefined);
  },
);

// ─── Report triggers ─────────────────────────────────────────────────────────

/**
 * reports/{id} (written by the app, firestore.rules): the reported account
 * has to prove it is still its owner. Its face-verified sign-ins are dropped,
 * so rules and callables refuse it (session_gate.ts), and
 * private/face.recheckRequired tells the app to refresh its token and show the
 * face check at once. confirmFaceVerification clears both.
 *
 * Only for a report from a chat both people are in, so nobody can lock out a
 * stranger by id.
 */
export const onReportCreated = onDocumentCreated(
  { database: FIRESTORE_DATABASE_ID, document: 'reports/{reportId}', region: REGION, retry: false },
  async (event) => {
    const report = event.data?.data() as { reporterId?: string; reportedId?: string; chatId?: string; reason?: string } | undefined;
    const { reporterId, reportedId, chatId } = report ?? {};
    if (!reporterId || !reportedId || !chatId || reporterId === reportedId) return;
    const chat = await db.collection('chats').doc(chatId).get();
    const members: string[] = chat.get('members') ?? [];
    if (!members.includes(reporterId) || !members.includes(reportedId)) {
      log.warn('report: not members of the chat, no face recheck', { reportId: event.params.reportId });
      return;
    }
    const user = await auth.getUser(reportedId).catch(() => null);
    if (!user) {
      log.warn('report: reported account not found', { reportId: event.params.reportId });
      return;
    }
    const faceRef = db.doc(`users/${reportedId}/private/face`);
    // A number exempt from the face check (App Review / test) is skipped only
    // if it has no face registered: it could never pass the check.
    if (user.phoneNumber && isFaceLoginExempt(user.phoneNumber)) {
      const face = await faceRef.get();
      if (face.get('enrolled') !== true) {
        log.info('report: exempt number without a face, no recheck', { reportId: event.params.reportId });
        await event.data?.ref.update({ action: 'none_exempt', actionAt: FieldValue.serverTimestamp() });
        return;
      }
    }
    // Every face-verified sign-in stops working. (A sign-in that carries
    // faceOk from a number change keeps it until the app shows the check,
    // which it does on recheckRequired below.)
    const claims = { ...(user.customClaims ?? {}) };
    delete claims[FACE_SESSIONS_CLAIM];
    await auth.setCustomUserClaims(reportedId, claims);
    await faceRef.set(
      {
        recheckRequired: true,
        recheckReason: 'reported',
        recheckAt: FieldValue.serverTimestamp(),
        recheckReportId: event.params.reportId,
      },
      { merge: true },
    );
    await event.data?.ref.update({ action: 'face_recheck', actionAt: FieldValue.serverTimestamp() });
    log.info('report: face recheck required', { reportId: event.params.reportId, reportedId, reason: report?.reason });
  },
);
