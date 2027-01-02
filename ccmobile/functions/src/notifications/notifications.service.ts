// ─── Push delivery ───────────────────────────────────────────────────────────
// Device rows: users/{uid}/devices/{deviceId}
//   { platform: 'android'|'ios', app: 'business'|'messenger', fid, voipToken, updatedAt }
//   fid = Firebase Installation ID from FirebaseMessaging.onRegistered (FCM direct-send target).
// The app writes its own rows; only this module reads them.
import { createPrivateKey, randomUUID, sign } from 'node:crypto';
import { connect } from 'node:http2';
import type { FidMulticastMessage } from 'firebase-admin/messaging';
import type { DocumentSnapshot } from 'firebase-admin/firestore';
import { bucket, db, messaging } from '../config/firebase_admin';
import { APNS_KEY_ID, APNS_KEY_P8, APNS_PRODUCTION, APNS_TEAM_ID, IOS_BUNDLE_IDS, type AppVariant } from '../config/environment';
import { log } from '../utils/logger';

export interface DeviceRow {
  id: string;
  uid: string;
  platform: 'android' | 'ios';
  app: AppVariant;
  fid?: string | null;
  voipToken?: string | null;
  /** iOS APNs device token for ordinary (alert) pushes, sent straight to APNs. */
  apnsToken?: string | null;
}

export async function devicesFor(uids: string[], options: { allApps?: boolean } = {}): Promise<DeviceRow[]> {
  const rows: DeviceRow[] = [];
  await Promise.all(
    uids.map(async (uid) => {
      if (options.allApps) {
        const all = await db.collection(`users/${uid}/devices`).get();
        all.forEach((d) => rows.push({ id: d.id, uid, ...(d.data() as Omit<DeviceRow, 'id' | 'uid'>) }));
        return;
      }
      // Read the user's activeApp so we only push to the app they're signed
      // into right now — both Messenger and Business share one uid but the
      // user is only active in one at a time.
      const userSnap = await db.collection('users').doc(uid).get();
      const activeApp = (userSnap.get('activeApp') as string | undefined) ?? null;
      const snap = await db.collection(`users/${uid}/devices`).get();
      snap.forEach((d) => {
        const row = { id: d.id, uid, ...(d.data() as Omit<DeviceRow, 'id' | 'uid'>) };
        // Only include devices for the app the user is currently signed into.
        // Fall back to all devices when activeApp is not set (legacy accounts).
        if (!activeApp || row.app === activeApp) {
          rows.push(row);
        }
      });
    }),
  );
  return rows;
}

const INVALID_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
  'messaging/invalid-argument',
]);

/** Send one FCM message to many devices; drops installation IDs FCM reports as dead. */
export async function sendFcm(
  devices: DeviceRow[],
  build: (d: DeviceRow) => Omit<FidMulticastMessage, 'fids'>,
): Promise<number> {
  const withToken = devices.filter((d) => d.fid);
  let sent = 0;
  // Group devices that get an identical payload (same platform+app).
  const groups = new Map<string, DeviceRow[]>();
  for (const d of withToken) {
    const key = `${d.platform}:${d.app}`;
    groups.set(key, [...(groups.get(key) ?? []), d]);
  }
  for (const group of groups.values()) {
    for (let i = 0; i < group.length; i += 500) {
      const chunk = group.slice(i, i + 500);
      const res = await messaging().sendEachForMulticast({ ...build(chunk[0]), fids: chunk.map((d) => d.fid!) });
      sent += res.successCount;
      await Promise.all(
        res.responses.map(async (r, idx) => {
          const code = r.error?.code;
          if (code && INVALID_TOKEN_CODES.has(code)) {
            const dead = chunk[idx];
            await db.doc(`users/${dead.uid}/devices/${dead.id}`).update({ fid: null }).catch(() => undefined);
          } else if (r.error) {
            log.warn('FCM send error', { code, uid: chunk[idx].uid });
          }
        }),
      );
    }
  }
  return sent;
}

// ── APNs VoIP (PushKit) ──────────────────────────────────────────────────────
let cachedJwt: { token: string; at: number } | null = null;

function apnsJwt(): string | null {
  const p8 = APNS_KEY_P8.value();
  const keyId = APNS_KEY_ID.value();
  const teamId = APNS_TEAM_ID.value();
  if (!p8 || !p8.includes('PRIVATE KEY') || !keyId || !teamId) return null;
  // Apple accepts a provider token for up to 60 min; refresh every 50.
  if (cachedJwt && Date.now() - cachedJwt.at < 50 * 60_000) return cachedJwt.token;
  const header = Buffer.from(JSON.stringify({ alg: 'ES256', kid: keyId })).toString('base64url');
  const claims = Buffer.from(JSON.stringify({ iss: teamId, iat: Math.floor(Date.now() / 1000) })).toString('base64url');
  const signature = sign('sha256', Buffer.from(`${header}.${claims}`), {
    key: createPrivateKey(p8.replace(/\\n/g, '\n')),
    dsaEncoding: 'ieee-p1363',
  }).toString('base64url');
  cachedJwt = { token: `${header}.${claims}.${signature}`, at: Date.now() };
  return cachedJwt.token;
}

type ApnsKind = 'voip' | 'alert';

/**
 * Send one payload straight to APNs for each device (HTTP/2, token auth).
 *   voip:  PushKit, topic <bundle>.voip, rings CallKit (voipToken)
 *   alert: a normal notification, topic <bundle> (apnsToken)
 * TestFlight / App Store builds have production tokens and Xcode debug builds
 * sandbox ones: the configured host is tried first and a BadDeviceToken is
 * retried on the other. Tokens APNs reports dead are cleared. Returns how
 * many APNs accepted.
 */
async function sendApns(kind: ApnsKind, targets: DeviceRow[], payload: Record<string, unknown>, expiresInSeconds: number): Promise<number> {
  if (targets.length === 0) return 0;
  const jwt = apnsJwt();
  if (!jwt) {
    log.warn('APNs not configured (APNS_KEY_P8 / APNS_KEY_ID); iOS pushes are off', { kind });
    return 0;
  }
  const field = kind === 'voip' ? 'voipToken' : 'apnsToken';
  const primary = APNS_PRODUCTION.value() ? 'https://api.push.apple.com' : 'https://api.sandbox.push.apple.com';
  const secondary = APNS_PRODUCTION.value() ? 'https://api.sandbox.push.apple.com' : 'https://api.push.apple.com';
  const body = JSON.stringify(payload);
  const wrongEnv: DeviceRow[] = [];
  let accepted = await postApns(kind, primary, targets, jwt, body, expiresInSeconds, wrongEnv);
  if (wrongEnv.length > 0) {
    const stillBad: DeviceRow[] = [];
    accepted += await postApns(kind, secondary, wrongEnv, jwt, body, expiresInSeconds, stillBad);
    await Promise.all(stillBad.map((d) =>
      db.doc(`users/${d.uid}/devices/${d.id}`).update({ [field]: null }).catch(() => undefined)));
  }
  return accepted;
}

/** Deliver VoIP pushes. Returns how many were accepted by APNs. */
export async function sendVoip(devices: DeviceRow[], payload: Record<string, unknown>, expiresInSeconds = 30): Promise<number> {
  const targets = devices.filter((d) => d.platform === 'ios' && d.voipToken);
  return sendApns('voip', targets, { aps: { 'content-available': 1 }, ...payload }, expiresInSeconds);
}

/**
 * Download URL for a Storage object, from the token Firebase Storage keeps in
 * its metadata. The iOS notification extension fetches the sender's photo
 * with it (it has no Firebase sign-in). Empty when there is no token.
 */
async function downloadUrl(path: string): Promise<string> {
  if (!path) return '';
  try {
    const file = bucket().file(path);
    const [meta] = await file.getMetadata();
    const token = String(meta.metadata?.firebaseStorageDownloadTokens ?? '').split(',')[0];
    if (!token) return '';
    return `https://firebasestorage.googleapis.com/v0/b/${file.bucket.name}/o/${encodeURIComponent(path)}?alt=media&token=${token}`;
  } catch {
    return '';
  }
}

/**
 * senderFields without the photo URL, so no Cloud Storage call. Enough for
 * Android, which loads the photo by its Storage path.
 */
export function senderBasics(user: DocumentSnapshot): Record<string, string> {
  // Anonymous group messages: no name, number or photo.
  if (user.id === 'anonymous') return { senderId: 'anonymous', senderName: 'Anonymous', senderPhone: '', senderPhotoPath: '' };
  const photoPath = user.get('privacyPublic.profilePhoto') === 'Nobody'
    ? '' : ((user.get('photoPath') as string | undefined) ?? '');
  return {
    senderId: user.id,
    senderName: (user.get('displayName') as string | undefined) ?? (user.get('phoneNumber') as string | undefined) ?? 'Someone',
    senderPhone: (user.get('phoneNumber') as string | undefined) ?? '',
    senderPhotoPath: photoPath,
  };
}

/**
 * Who a notification is from, for the phone to draw it: the iOS extension
 * shows the photo and the name saved in contacts (else the number); Android
 * draws it in the app. The photo respects the sender's profile-photo privacy.
 */
export async function senderFields(user: DocumentSnapshot): Promise<Record<string, string>> {
  const basics = senderBasics(user);
  return { ...basics, senderPhotoUrl: await downloadUrl(basics.senderPhotoPath) };
}

export interface AlertPush {
  title: string;
  body: string;
  /** Flat string values, readable by the app and the notification extension. */
  data: Record<string, string>;
  /** Groups notifications of one chat. */
  threadId?: string;
  /** UNNotificationCategory (MESSAGE carries the Reply action). */
  category?: string;
  /** Bundled sound file name; the phone's default when absent. */
  sound?: string;
  expiresInSeconds?: number;
}

/**
 * A normal notification to iOS devices that have an APNs token, straight to
 * APNs (iOS did not produce Firebase installation ids, so FCM had no target).
 * gcm.message_id lets the Firebase Messaging plugin treat it like an FCM
 * message, so tapping it opens the chat (onMessageOpenedApp) as before.
 */
export async function sendIosAlert(devices: DeviceRow[], push: AlertPush): Promise<number> {
  const targets = devices.filter((d) => d.platform === 'ios' && d.apnsToken);
  return sendApns('alert', targets, {
    aps: {
      alert: { title: push.title, body: push.body },
      sound: push.sound ?? 'default',
      'mutable-content': 1,
      ...(push.threadId ? { 'thread-id': push.threadId } : {}),
      ...(push.category ? { category: push.category } : {}),
    },
    'gcm.message_id': randomUUID(),
    ...push.data,
  }, push.expiresInSeconds ?? 24 * 3600);
}

async function postApns(
  kind: ApnsKind,
  host: string,
  targets: DeviceRow[],
  jwt: string,
  body: string,
  expiresInSeconds: number,
  badToken: DeviceRow[],
): Promise<number> {
  const field = kind === 'voip' ? 'voipToken' : 'apnsToken';
  const session = connect(host);
  let accepted = 0;
  try {
    await Promise.all(
      targets.map(
        (d) =>
          new Promise<void>((resolve) => {
            const req = session.request({
              ':method': 'POST',
              ':path': `/3/device/${d[field]}`,
              authorization: `bearer ${jwt}`,
              'apns-topic': kind === 'voip' ? `${IOS_BUNDLE_IDS[d.app]}.voip` : IOS_BUNDLE_IDS[d.app],
              'apns-push-type': kind,
              'apns-priority': '10',
              'apns-expiration': String(Math.floor(Date.now() / 1000) + expiresInSeconds),
            });
            let status = 0;
            let res = '';
            req.on('response', (headers) => { status = Number(headers[':status']); });
            req.on('data', (chunk) => { res += chunk; });
            req.on('end', async () => {
              if (status === 200) accepted += 1;
              else if (status === 400 && res.includes('BadDeviceToken')) badToken.push(d);
              else {
                log.warn('APNs rejected', { kind, host, status, body: res.slice(0, 200), uid: d.uid });
                if (status === 410 || res.includes('Unregistered')) {
                  await db.doc(`users/${d.uid}/devices/${d.id}`).update({ [field]: null }).catch(() => undefined);
                }
              }
              resolve();
            });
            req.on('error', (err) => { log.warn('APNs request error', { kind, host, err: String(err) }); resolve(); });
            req.setTimeout(8000, () => { req.close(); resolve(); });
            req.end(body);
          }),
      ),
    );
  } finally {
    session.close();
  }
  return accepted;
}
