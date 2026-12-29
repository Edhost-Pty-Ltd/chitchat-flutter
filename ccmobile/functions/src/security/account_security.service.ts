// ─── New sign-in alerts, "Secure my account", business verification ──────────
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { auth, db } from '../config/firebase_admin';
import { APNS_KEY_P8, FIRESTORE_DATABASE_ID, REGION } from '../config/environment';
import { FACE_OK_CLAIM, forgetCompanion } from '../auth/session_gate';
import { parse, requirePrimaryDevice, requireUid } from '../utils/validators';
import { log } from '../utils/logger';
import { consumeRateLimit } from './security.service';
import { placeFromHeaders, pushSecurityAlert, recordSecurityEvent } from './events';

/** "iPhone 15 · Johannesburg" style label of a device row. */
export function deviceLabel(d: { model?: string; platform?: string }): string {
  return d.model?.trim() || (d.platform === 'ios' ? 'an iPhone' : d.platform === 'android' ? 'an Android phone' : 'a new device');
}

/**
 * A device row appears (or its single-login flag is cleared) = a new sign-in.
 * Log it, and when the account has other devices warn them. The alert never
 * blocks anything; "Secure my account" is the user's answer to it.
 */
export const onNewSignIn = onDocumentWritten(
  { database: FIRESTORE_DATABASE_ID, document: 'users/{userId}/devices/{deviceId}', region: REGION, secrets: [APNS_KEY_P8], retry: false },
  async (event) => {
    const before = event.data?.before.exists ? event.data.before.data() : null;
    const after = event.data?.after.exists ? event.data.after.data() : null;
    const signedInAgain = before?.forceLogout === true && after != null && after.forceLogout !== true;
    if (!after || (before && !signedInAgain) || after.forceLogout === true) return;
    const { userId, deviceId } = event.params;
    const others = (await db.collection(`users/${userId}/devices`).get()).docs.filter((d) => d.id !== deviceId && d.get('forceLogout') !== true);
    const label = deviceLabel(after);
    const first = others.length === 0;
    const id = await recordSecurityEvent(userId, {
      type: 'newSignIn',
      title: `New sign-in on ${label}`,
      body: first ? 'You signed in on this device.' : 'Was this you? If not, secure your account.',
      deviceId,
      deviceName: label,
      alert: !first,
    });
    if (first) return;
    await pushSecurityAlert(userId, deviceId, 'New sign-in to your account', `New sign-in on ${label}. Was this you?`, id);
  },
);

/** Same alert for a linked device (desktop, web, tablet) approved on the phone. */
export async function announceLinkedDevice(uid: string, deviceId: string, name: string, headers?: Record<string, string | string[] | undefined>): Promise<void> {
  try {
    const id = await recordSecurityEvent(uid, {
      type: 'newLinkedDevice',
      title: `New linked device: ${name}`,
      body: 'Was this you? If not, secure your account.',
      deviceId,
      deviceName: name,
      place: placeFromHeaders(headers),
      alert: true,
    });
    await pushSecurityAlert(uid, null, 'New linked device', `${name} was linked to your account. Was this you?`, id);
  } catch (err) {
    log.warn('linked device alert failed', { uid, err: String(err) });
  }
}

/**
 * "Secure my account": sign every other phone and linked device out. The
 * other phones are flagged (the app signs out at once), companions are removed,
 * and refresh tokens are revoked so no session can renew. This session gets a
 * fresh token (it already passed the face check) and signs back in.
 */
export const secureMyAccount = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const { keepDeviceId } = parse(z.object({ keepDeviceId: z.string().max(128).default('') }).strict(), request.data ?? {});
  await consumeRateLimit(`secure:${uid}`, 10, 3600);
  const app = request.auth?.token?.app === 'business' ? 'business' : 'messenger';
  const writer = db.bulkWriter();
  const phones = await db.collection(`users/${uid}/devices`).get();
  let signedOut = 0;
  for (const d of phones.docs) {
    if (d.id === keepDeviceId) continue;
    void writer.update(d.ref, { forceLogout: true, logoutReason: 'Signed out to secure the account', loggedOutAt: FieldValue.serverTimestamp() });
    signedOut += 1;
  }
  const linked = await db.collection(`users/${uid}/linkedDevices`).get();
  for (const d of linked.docs) {
    void writer.delete(d.ref);
    forgetCompanion(uid, d.id);
    signedOut += 1;
  }
  const alerts = await db.collection(`users/${uid}/securityEvents`).where('resolved', '==', false).get();
  for (const a of alerts.docs) void writer.update(a.ref, { resolved: true });
  await writer.close();
  await auth.revokeRefreshTokens(uid);
  const customToken = await auth.createCustomToken(uid, { app, [FACE_OK_CLAIM]: true });
  await recordSecurityEvent(uid, { type: 'secured', title: 'You secured your account', body: `${signedOut} other ${signedOut === 1 ? 'device was' : 'devices were'} signed out.` });
  return { customToken, signedOut };
});

const deviceIdSchema = z.string().regex(/^[A-Za-z0-9._:-]{1,128}$/);

/** Rename a linked device, or hide it from the list (it stays linked). */
export const updateLinkedDevice = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const input = parse(
    z.object({ deviceId: deviceIdSchema, name: z.string().trim().min(1).max(60).optional(), hidden: z.boolean().optional() }).strict()
      .refine((v) => v.name !== undefined || v.hidden !== undefined, 'Nothing to change'),
    request.data,
  );
  const ref = db.doc(`users/${uid}/linkedDevices/${input.deviceId}`);
  if (!(await ref.get()).exists) throw new HttpsError('not-found', 'Device not found');
  await ref.update({
    ...(input.name !== undefined ? { customName: input.name } : {}),
    ...(input.hidden !== undefined ? { hidden: input.hidden } : {}),
  });
  return { ok: true };
});

const verificationSchema = z.object({
  businessName: z.string().trim().min(2).max(120),
  registrationNumber: z.string().trim().max(60).optional(),
  website: z.string().trim().max(200).optional(),
  note: z.string().trim().max(500).optional(),
}).strict();

/**
 * A business asks for the verified tick. Creates a request for staff; the
 * status only ever changes from the server (staff tooling), never from the app.
 * users/{uid}.verifiedBusiness is set by staff, never by the account.
 */
export const requestBusinessVerification = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const input = parse(verificationSchema, request.data);
  const user = await db.collection('users').doc(uid).get();
  if (user.get('accountType') !== 'business') throw new HttpsError('failed-precondition', 'Verification is for business accounts');
  if (user.get('verifiedBusiness') === true) throw new HttpsError('already-exists', 'This business is already verified');
  await consumeRateLimit(`verify-req:${uid}`, 3, 24 * 3600);
  const ref = db.collection('verificationRequests').doc(uid);
  const existing = await ref.get();
  if (existing.exists && existing.get('status') === 'pending') throw new HttpsError('already-exists', 'Your request is already being reviewed');
  await ref.set({
    uid,
    phoneNumber: user.get('phoneNumber') ?? null,
    ...input,
    status: 'pending',
    createdAt: FieldValue.serverTimestamp(),
  });
  await db.doc(`users/${uid}/security/state`).set({ verificationStatus: 'pending' }, { merge: true });
  return { status: 'pending' };
});
