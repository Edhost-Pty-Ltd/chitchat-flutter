// ─── Linked (companion) devices ──────────────────────────────────────────────
// Port of react-native/server/src/http/routes/features.ts (device-links and
// /me/devices) and db/repositories/linkedDevices.ts, on Firestore:
//   deviceLinks/{requestId}                  pending pairing requests (server-only)
//   users/{uid}/linkedDevices/{deviceId}     the owner's devices (owner reads, server writes)
//
// Pairing, same as RN:
//   1. New device: signInAnonymously → createDeviceLink(requestId, displayCode, device…)
//      and shows the QR (chitchat://link/<requestId>) or the code XXXXX-XXXXX.
//   2. Primary phone: scans the QR (or findDeviceLinkByCode) → claimDeviceLink.
//   3. New device polls getDeviceLink every 2 s; once claimed it receives a
//      custom token for the owner's uid with {companion: true, deviceId} and
//      signs in with it. Removing the device makes rules and callables refuse it.
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { z } from 'zod';
import { auth, db } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { appVariantSchema, parse, requirePrimaryDevice, requireSignedIn, requireUid } from '../utils/validators';
import { log } from '../utils/logger';
import { forgetCompanion } from '../auth/session_gate';
import { announceLinkedDevice } from '../security/account_security.service';

/** RN LINK_TOKEN_TTL_MS. */
export const LINK_TOKEN_TTL_MS = 10 * 60 * 1000;

const deviceTypeSchema = z.enum(['phone', 'tablet', 'desktop', 'web']);
const platformSchema = z.enum(['ios', 'android', 'web']);
// Ids become Firestore document ids, so they are restricted to safe characters.
const requestIdSchema = z.string().regex(/^[A-Za-z0-9_-]{16,128}$/);
const deviceIdSchema = z.string().regex(/^[A-Za-z0-9._:-]{1,128}$/);
const displayCodeSchema = z
  .string()
  .min(4)
  .max(16)
  .transform((s) => s.replace(/[\s-]/g, '').toUpperCase());

const createLinkSchema = z
  .object({
    requestId: requestIdSchema,
    displayCode: displayCodeSchema,
    deviceId: deviceIdSchema,
    deviceName: z.string().max(256).nullable().optional(),
    deviceType: deviceTypeSchema.default('phone'),
    os: z.string().max(128).nullable().optional(),
    platform: platformSchema.default('android'),
    app: appVariantSchema.default('business'),
  })
  .strict();

const links = () => db.collection('deviceLinks');
const devicesOf = (uid: string) => db.collection('users').doc(uid).collection('linkedDevices');

function isAnonymous(token: { firebase?: { sign_in_provider?: string } }): boolean {
  return token.firebase?.sign_in_provider === 'anonymous';
}

/** New device asks to be linked (RN POST /device-links). */
export const createDeviceLink = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  const requesterUid = requireSignedIn(request);
  const body = parse(createLinkSchema, request.data);
  const now = Date.now();
  try {
    await links().doc(body.requestId).create({
      displayCode: body.displayCode,
      requesterUid,
      requesterAnonymous: isAnonymous(request.auth!.token),
      deviceId: body.deviceId,
      deviceName: body.deviceName ?? null,
      deviceType: body.deviceType,
      os: body.os ?? null,
      platform: body.platform,
      app: body.app,
      consumed: false,
      ownerUid: null,
      consumedByName: null,
      consumedAt: null,
      createdAt: FieldValue.serverTimestamp(),
      expiresAt: Timestamp.fromMillis(now + LINK_TOKEN_TTL_MS),
    });
  } catch (err) {
    if ((err as { code?: number }).code === 6) throw new HttpsError('already-exists', 'Link request already exists');
    throw err;
  }
  return { requestId: body.requestId, displayCode: body.displayCode };
});

/** New device polls its request (RN GET /device-links/:requestId). */
export const getDeviceLink = onCall({ region: REGION, maxInstances: 50 }, async (request) => {
  const requesterUid = requireSignedIn(request);
  const { requestId } = parse(z.object({ requestId: requestIdSchema }).strict(), request.data);
  const snap = await links().doc(requestId).get();
  if (!snap.exists || snap.get('requesterUid') !== requesterUid) {
    throw new HttpsError('not-found', 'Link request not found');
  }
  const expired = Date.now() > (snap.get('expiresAt') as Timestamp).toMillis();
  const ownerUid = snap.get('ownerUid') as string | null;
  if (!snap.get('consumed') || !ownerUid) {
    return { consumed: false, expired, ownerUid: null, customToken: null };
  }
  if (expired) return { consumed: true, expired: true, ownerUid, customToken: null };
  // One approval, one sign-in: the token is handed out once. A second poll
  // (a copied request id, a replay) gets nothing and must pair again.
  const first = await db.runTransaction(async (tx) => {
    const fresh = await tx.get(snap.ref);
    if (fresh.get('tokenIssuedAt')) return false;
    tx.update(snap.ref, { tokenIssuedAt: FieldValue.serverTimestamp() });
    return true;
  });
  if (!first) throw new HttpsError('failed-precondition', 'This link was already used. Scan a new code.');
  try {
    // The companion acts as the owner, so it signs in as the owner's uid.
    // A web companion becomes whichever app scanned it (ownerApp): the
    // browser is just "ChitChat" and shows that app's features. Native
    // companions keep their own installed app.
    const app = snap.get('platform') === 'web'
      ? ((snap.get('ownerApp') as string | null) ?? (snap.get('app') as string))
      : (snap.get('app') as string);
    const customToken = await auth.createCustomToken(ownerUid, {
      companion: true,
      deviceId: snap.get('deviceId') as string,
      app,
    });
    return { consumed: true, expired: false, ownerUid, customToken };
  } catch (err) {
    log.error('createCustomToken failed', { err: String(err) });
    throw new HttpsError('internal', 'Could not finish linking. Please try again.');
  }
});

/** Primary looks up a typed code (RN GET /device-links?code=). */
export const findDeviceLinkByCode = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  await requireUid(request);
  requirePrimaryDevice(request);
  const raw = (request.data as { code?: unknown } | null)?.code;
  const code = typeof raw === 'string' ? raw.replace(/[\s-]/g, '').toUpperCase() : '';
  if (code.length < 4 || code.length > 16) return { requestId: null };
  const snap = await links().where('displayCode', '==', code).where('consumed', '==', false).limit(5).get();
  const now = Date.now();
  const live = snap.docs.find((d) => (d.get('expiresAt') as Timestamp).toMillis() > now);
  return { requestId: live?.id ?? null };
});

/** Primary approves a request (RN POST /device-links/claim). */
export const claimDeviceLink = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  const ownerUid = await requireUid(request);
  requirePrimaryDevice(request);
  const { requestId, ownerName, app } = parse(
    z.object({
      requestId: requestIdSchema,
      ownerName: z.string().max(256).nullable().optional(),
      /** The app the approving phone is (older apps do not send it). */
      app: appVariantSchema.optional(),
    }).strict(),
    request.data,
  );
  const tokenApp = request.auth?.token?.app;
  const ownerApp = app ?? (tokenApp === 'business' || tokenApp === 'messenger' ? tokenApp : null);
  const error = await db.runTransaction(async (tx) => {
    const ref = links().doc(requestId);
    const snap = await tx.get(ref);
    if (!snap.exists) return 'Link request not found.';
    const requester = snap.get('requesterUid') as string | null;
    if (requester && requester === ownerUid) return 'You cannot link a device to itself.';
    if (snap.get('consumed')) return 'This request has already been used.';
    if (Date.now() > (snap.get('expiresAt') as Timestamp).toMillis()) return 'This request has expired.';

    tx.update(ref, {
      consumed: true,
      ownerUid,
      consumedByName: ownerName ?? null,
      consumedAt: FieldValue.serverTimestamp(),
      ownerApp,
    });
    const deviceId = snap.get('deviceId') as string;
    tx.set(
      devicesOf(ownerUid).doc(deviceId),
      {
        name: (snap.get('deviceName') as string | null) ?? 'Companion Device',
        type: snap.get('deviceType'),
        os: (snap.get('os') as string | null) ?? '',
        platform: snap.get('platform'),
        isCompanion: true,
        linkedAt: FieldValue.serverTimestamp(),
        lastActiveAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    forgetCompanion(ownerUid, deviceId);
    return null;
  });
  if (error) throw new HttpsError('failed-precondition', error);
  log.info('device linked', { ownerUid, requestId });
  // Security alert + log (never blocks the link).
  const linkedSnap = await links().doc(requestId).get();
  await announceLinkedDevice(ownerUid, linkedSnap.get('deviceId') as string, (linkedSnap.get('deviceName') as string | null) ?? 'a new device', request.rawRequest?.headers);
  return { success: true };
});

const registerSchema = z
  .object({
    deviceId: deviceIdSchema,
    name: z.string().min(1).max(256),
    type: deviceTypeSchema.default('phone'),
    os: z.string().max(128).default(''),
    platform: platformSchema.default('android'),
  })
  .strict();

/** Every device registers itself on sign-in (RN POST /me/devices). */
export const registerDevice = onCall({ region: REGION, maxInstances: 50 }, async (request) => {
  const uid = await requireUid(request);
  const body = parse(registerSchema, request.data);
  const token = request.auth!.token;
  const companion = token.companion === true;
  if (companion && body.deviceId !== token.deviceId) {
    throw new HttpsError('permission-denied', 'A companion can only register itself');
  }
  const ref = devicesOf(uid).doc(body.deviceId);
  await db.runTransaction(async (tx) => {
    const existing = await tx.get(ref);
    tx.set(
      ref,
      {
        name: body.name,
        type: body.type,
        os: body.os,
        platform: body.platform,
        isCompanion: companion,
        lastActiveAt: FieldValue.serverTimestamp(),
        ...(existing.exists ? {} : { linkedAt: FieldValue.serverTimestamp() }),
      },
      { merge: true },
    );
  });
  return { ok: true };
});

/** RN POST /me/devices/:deviceId/touch. */
export const touchDevice = onCall({ region: REGION, maxInstances: 50 }, async (request) => {
  const uid = await requireUid(request);
  const { deviceId } = parse(z.object({ deviceId: deviceIdSchema }).strict(), request.data);
  const ref = devicesOf(uid).doc(deviceId);
  try {
    await ref.update({ lastActiveAt: FieldValue.serverTimestamp() });
  } catch (err) {
    if ((err as { code?: number }).code !== 5) throw err; // NOT_FOUND: nothing to touch (RN: UPDATE of 0 rows)
  }
  return { ok: true };
});

/** Delete the device and the push registration it made, so it stops getting the owner's pushes. */
async function deleteDevice(uid: string, deviceId: string): Promise<void> {
  const batch = db.batch();
  batch.delete(devicesOf(uid).doc(deviceId));
  batch.delete(db.collection('users').doc(uid).collection('devices').doc(deviceId));
  await batch.commit();
  forgetCompanion(uid, deviceId);
}

/** RN DELETE /me/devices/:deviceId. */
export const removeDevice = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const { deviceId } = parse(z.object({ deviceId: deviceIdSchema }).strict(), request.data);
  await deleteDevice(uid, deviceId);
  log.info('device removed', { uid });
  return { ok: true };
});

/** RN DELETE /me/devices?keep=<deviceId>. */
export const removeOtherDevices = onCall({ region: REGION, maxInstances: 20 }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const { keep } = parse(z.object({ keep: z.string().max(128).default('') }).strict(), request.data ?? {});
  const snap = await devicesOf(uid).get();
  const removed = snap.docs.map((d) => d.id).filter((id) => id !== keep);
  for (const id of removed) await deleteDevice(uid, id);
  log.info('other devices removed', { uid, count: removed.length });
  return { ok: true, removed: removed.length };
});
