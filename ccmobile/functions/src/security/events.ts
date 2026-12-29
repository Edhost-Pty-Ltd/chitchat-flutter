// ─── Security activity log and alerts ────────────────────────────────────────
// users/{uid}/securityEvents/{id}: what happened to the account (sign-ins, PIN
// changes, linked devices). The owner reads it in Security activity; only
// functions write it. A "new sign-in" event also pushes to the other devices.
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { devicesFor, sendFcm, sendIosAlert } from '../notifications/notifications.service';
import { log } from '../utils/logger';

export type SecurityEventType =
  | 'newSignIn'
  | 'newLinkedDevice'
  | 'pinSet'
  | 'pinChanged'
  | 'pinRemoved'
  | 'pinLocked'
  | 'pinResetRequested'
  | 'recoveryEmailSet'
  | 'secured'
  | 'deviceRemoved';

export interface SecurityEventInput {
  type: SecurityEventType;
  title: string;
  body?: string;
  /** The device this is about (so that device does not see its own alert). */
  deviceId?: string;
  deviceName?: string;
  /** Best effort, from request headers. */
  place?: string | null;
  /** Shows "Was this you?" with the Secure my account action. */
  alert?: boolean;
}

const KEEP_DAYS = 180;

export async function recordSecurityEvent(uid: string, e: SecurityEventInput): Promise<string> {
  const ref = db.collection(`users/${uid}/securityEvents`).doc();
  await ref.set({
    type: e.type,
    title: e.title,
    body: e.body ?? null,
    deviceId: e.deviceId ?? null,
    deviceName: e.deviceName ?? null,
    place: e.place ?? null,
    alert: e.alert === true,
    resolved: false,
    createdAt: FieldValue.serverTimestamp(),
    expiresAt: Timestamp.fromMillis(Date.now() + KEEP_DAYS * 864e5),
  });
  return ref.id;
}

/** Push to every device of [uid] except [exceptDeviceId]; never throws. */
export async function pushSecurityAlert(uid: string, exceptDeviceId: string | null, title: string, body: string, eventId: string): Promise<number> {
  try {
    const devices = (await devicesFor([uid])).filter((d) => d.id !== exceptDeviceId);
    if (devices.length === 0) return 0;
    const data = { type: 'security', eventId };
    const [fcm, apns] = await Promise.all([
      sendFcm(devices.filter((d) => !(d.platform === 'ios' && d.apnsToken)), () => ({
        notification: { title, body },
        data,
        android: { priority: 'high' as const, notification: { channelId: 'messages', tag: 'security' } },
      })),
      sendIosAlert(devices, { title, body, data, threadId: 'security' }),
    ]);
    return fcm + apns;
  } catch (err) {
    log.warn('security push failed', { uid, err: String(err) });
    return 0;
  }
}

/** "Johannesburg" from the edge headers when the platform provides them. */
export function placeFromHeaders(headers: Record<string, string | string[] | undefined> | undefined): string | null {
  if (!headers) return null;
  const pick = (k: string) => {
    const v = headers[k];
    return typeof v === 'string' && v.length < 80 ? v : null;
  };
  const city = pick('x-appengine-city');
  const country = pick('x-appengine-country');
  if (city && city !== '?') return country && country !== 'ZZ' ? `${city}, ${country}` : city;
  return country && country !== 'ZZ' ? country : null;
}
