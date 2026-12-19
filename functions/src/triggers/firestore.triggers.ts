// ─── Status triggers ─────────────────────────────────────────────────────────
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { db } from '../config/firebase_admin';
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
