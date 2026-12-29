// ─── Two-step verification (6-digit PIN) and account recovery ────────────────
//   twoStepPins/{uid}      server-only: { hash, salt, failed, lockedUntil, ... }
//   twoStepTickets/{id}    server-only: a sign-in waiting for its PIN (10 min)
//   accountRecovery/{uid}  server-only: { email, verified:false }
//   users/{uid}/security/state   what the app may show (read-only for the owner)
// verifyOtp withholds the custom token when a PIN is set and returns a ticket;
// verifyTwoStepPin trades ticket + PIN for the token. Sessions that are
// already signed in are never asked: they passed OTP and the face check.
import { randomBytes } from 'node:crypto';
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { z } from 'zod';
import { auth, db } from '../config/firebase_admin';
import { OTP_PEPPER, REGION } from '../config/environment';
import { FACE_OK_CLAIM } from '../auth/session_gate';
import { parse, requirePrimaryDevice, requireUid } from '../utils/validators';
import { log } from '../utils/logger';
import { consumeRateLimit, sha256 } from './security.service';
import { FREE_ATTEMPTS, PIN_PATTERN, hashPin, lockoutSeconds, maskEmail, verifyPinHash } from './pin';
import { recordSecurityEvent } from './events';

const TICKET_TTL_MS = 10 * 60 * 1000;
const MAX_TICKET_ATTEMPTS = 5;

interface PinDoc { hash: string; salt: string; failed?: number; lockedUntil?: Timestamp | null; resetAt?: Timestamp | null }

/** A forgotten PIN is cleared this long after it was asked for (and can be cancelled meanwhile). */
export const PIN_RESET_DELAY_MS = 7 * 24 * 3600 * 1000;

const pinRef = (uid: string) => db.collection('twoStepPins').doc(uid);
const stateRef = (uid: string) => db.doc(`users/${uid}/security/state`);

/**
 * Is the PIN required for [uid]? A reset the owner asked for more than 7 days
 * ago takes the PIN away here, the first time anyone signs in after it.
 */
export async function isTwoStepEnabled(uid: string): Promise<boolean> {
  const snap = await pinRef(uid).get();
  if (!snap.exists) return false;
  const resetAt = (snap.get('resetAt') as Timestamp | null | undefined)?.toMillis();
  if (resetAt && resetAt <= Date.now()) {
    await pinRef(uid).delete();
    await stateRef(uid).set({ twoStepEnabled: false, twoStepResetAt: FieldValue.delete() }, { merge: true });
    await recordSecurityEvent(uid, { type: 'pinRemoved', title: 'Two-step PIN was reset', body: 'The 7 day wait for a forgotten PIN is over.', alert: true }).catch(() => undefined);
    return false;
  }
  return true;
}

/** A sign-in that passed the OTP and now needs the PIN. Returns the opaque ticket. */
export async function createPinTicket(input: { uid: string; app: string; phone: string; faceExempt: boolean }): Promise<string> {
  const ticket = randomBytes(32).toString('base64url');
  await db.collection('twoStepTickets').doc(sha256(ticket)).set({
    uid: input.uid,
    app: input.app,
    phone: input.phone,
    faceExempt: input.faceExempt,
    attempts: 0,
    createdAt: FieldValue.serverTimestamp(),
    expiresAt: Timestamp.fromMillis(Date.now() + TICKET_TTL_MS),
  });
  return ticket;
}

/**
 * Check [pin] for [uid] and keep the failure count. Wrong tries lock the PIN
 * (lockoutSeconds); a right one resets the count. The count is changed in a
 * transaction so parallel guesses cannot skip the lock.
 */
async function checkPin(uid: string, pin: string, pepper: string): Promise<void> {
  const result = await db.runTransaction(async (tx) => {
    const snap = await tx.get(pinRef(uid));
    if (!snap.exists) return { kind: 'none' as const };
    const d = snap.data() as PinDoc;
    const now = Date.now();
    const until = d.lockedUntil?.toMillis() ?? 0;
    if (until > now) return { kind: 'locked' as const, seconds: Math.ceil((until - now) / 1000) };
    if (verifyPinHash(pin, pepper, d)) {
      if ((d.failed ?? 0) > 0 || d.resetAt) tx.update(pinRef(uid), { failed: 0, lockedUntil: null, resetAt: null });
      return { kind: 'ok' as const };
    }
    const failed = (d.failed ?? 0) + 1;
    const lock = lockoutSeconds(failed);
    tx.update(pinRef(uid), { failed, lockedUntil: lock > 0 ? Timestamp.fromMillis(now + lock * 1000) : null });
    return { kind: 'wrong' as const, failed, lock };
  });
  if (result.kind === 'ok') return;
  if (result.kind === 'none') throw new HttpsError('failed-precondition', 'Two-step verification is not on');
  if (result.kind === 'locked') {
    throw new HttpsError('resource-exhausted', `Too many wrong PINs. Try again in ${Math.ceil(result.seconds / 60)} min.`, {
      code: 'PIN_LOCKED', retryAfterSeconds: result.seconds,
    });
  }
  if (result.lock > 0) {
    await recordSecurityEvent(uid, {
      type: 'pinLocked',
      title: 'Two-step PIN locked',
      body: 'Someone entered the wrong PIN several times. It is locked for a while.',
      alert: true,
    }).catch(() => undefined);
    throw new HttpsError('resource-exhausted', `Too many wrong PINs. Try again in ${Math.ceil(result.lock / 60)} min.`, {
      code: 'PIN_LOCKED', retryAfterSeconds: result.lock,
    });
  }
  throw new HttpsError('permission-denied', `Wrong PIN. ${FREE_ATTEMPTS - result.failed} tries left.`, {
    code: 'PIN_WRONG', triesLeft: FREE_ATTEMPTS - result.failed,
  });
}

const pinSchema = z.string().regex(PIN_PATTERN, 'The PIN is 6 digits');
const emailSchema = z.string().trim().toLowerCase().email().max(200);

/** Turn two-step verification on, or change the PIN (then currentPin is needed). */
export const setTwoStepPin = onCall({ region: REGION, secrets: [OTP_PEPPER] }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const input = parse(
    z.object({ pin: pinSchema, currentPin: pinSchema.optional(), recoveryEmail: emailSchema.optional() }).strict(),
    request.data,
  );
  await consumeRateLimit(`pin-set:${uid}`, 10, 3600);
  const pepper = OTP_PEPPER.value();
  const had = await isTwoStepEnabled(uid);
  if (had) {
    if (!input.currentPin) throw new HttpsError('invalid-argument', 'Enter your current PIN');
    await checkPin(uid, input.currentPin, pepper);
  }
  const { hash, salt } = hashPin(input.pin, pepper);
  await pinRef(uid).set({ hash, salt, failed: 0, lockedUntil: null, updatedAt: FieldValue.serverTimestamp() });
  if (input.recoveryEmail) {
    await db.collection('accountRecovery').doc(uid).set({ email: input.recoveryEmail, verified: false, updatedAt: FieldValue.serverTimestamp() });
  }
  const email = input.recoveryEmail ?? ((await db.collection('accountRecovery').doc(uid).get()).get('email') as string | undefined);
  await stateRef(uid).set({
    twoStepEnabled: true,
    twoStepUpdatedAt: FieldValue.serverTimestamp(),
    ...(email ? { recoveryEmail: maskEmail(email), recoveryEmailVerified: false } : {}),
  }, { merge: true });
  await recordSecurityEvent(uid, { type: had ? 'pinChanged' : 'pinSet', title: had ? 'Two-step PIN changed' : 'Two-step verification turned on' });
  return { enabled: true };
});

/** Turn two-step verification off (needs the PIN). */
export const disableTwoStepPin = onCall({ region: REGION, secrets: [OTP_PEPPER] }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const { pin } = parse(z.object({ pin: pinSchema }).strict(), request.data);
  await consumeRateLimit(`pin-off:${uid}`, 10, 3600);
  await checkPin(uid, pin, OTP_PEPPER.value());
  await pinRef(uid).delete();
  await stateRef(uid).set({ twoStepEnabled: false, twoStepUpdatedAt: FieldValue.serverTimestamp() }, { merge: true });
  await recordSecurityEvent(uid, { type: 'pinRemoved', title: 'Two-step verification turned off', alert: true });
  return { enabled: false };
});

/**
 * Second step of a sign-in on a phone: the ticket from verifyOtp plus the PIN
 * gives the custom token. Not signed in yet, so it is limited per ticket
 * (5 tries), per account (lockout) and per IP.
 */
export const verifyTwoStepPin = onCall({ region: REGION, secrets: [OTP_PEPPER], maxInstances: 20 }, async (request) => {
  const input = parse(z.object({ ticket: z.string().min(20).max(100), pin: pinSchema }).strict(), request.data);
  const ip = request.rawRequest?.ip ?? 'unknown';
  await consumeRateLimit(`pin-ip:${sha256(ip)}`, 30, 3600);
  const ref = db.collection('twoStepTickets').doc(sha256(input.ticket));
  const t = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || (snap.get('expiresAt') as Timestamp).toMillis() < Date.now()) return null;
    if ((snap.get('attempts') as number) >= MAX_TICKET_ATTEMPTS) return 'spent' as const;
    tx.update(ref, { attempts: FieldValue.increment(1) });
    return snap.data() as { uid: string; app: string; phone: string; faceExempt: boolean };
  });
  if (!t) throw new HttpsError('deadline-exceeded', 'This sign-in expired. Request a new code.', { code: 'PIN_TICKET_EXPIRED' });
  if (t === 'spent') throw new HttpsError('resource-exhausted', 'Too many wrong PINs. Request a new code.', { code: 'PIN_TICKET_EXPIRED' });
  await checkPin(t.uid, input.pin, OTP_PEPPER.value());
  await ref.delete();
  await stateRef(t.uid).set({ twoStepResetAt: FieldValue.delete() }, { merge: true }).catch(() => undefined);
  const customToken = await auth.createCustomToken(t.uid, {
    app: t.app,
    ...(t.faceExempt ? { [FACE_OK_CLAIM]: true } : {}),
  });
  log.info('two-step verified', { uid: t.uid });
  return { customToken, uid: t.uid, phone: t.phone, faceRequired: !t.faceExempt };
});

/**
 * Recovery email. There is no email sender in this project yet, so the
 * address is stored UNVERIFIED and is not used to reset anything.
 */
export const setRecoveryEmail = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const { email } = parse(z.object({ email: emailSchema.nullable() }).strict(), request.data);
  await consumeRateLimit(`recovery-email:${uid}`, 10, 3600);
  if (email === null) {
    await db.collection('accountRecovery').doc(uid).delete();
    await stateRef(uid).set({ recoveryEmail: FieldValue.delete(), recoveryEmailVerified: FieldValue.delete() }, { merge: true });
    return { email: null };
  }
  await db.collection('accountRecovery').doc(uid).set({ email, verified: false, updatedAt: FieldValue.serverTimestamp() });
  await stateRef(uid).set({ recoveryEmail: maskEmail(email), recoveryEmailVerified: false }, { merge: true });
  await recordSecurityEvent(uid, { type: 'recoveryEmailSet', title: 'Recovery email added' });
  return { email: maskEmail(email), verified: false };
});

/**
 * "I forgot my PIN": from a phone that is already signed in, ask for the PIN to
 * be cleared after 7 days. The owner is alerted and may cancel (using the PIN
 * correctly cancels it too). Email is not used because there is no sender yet.
 */
export const requestPinReset = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  if (!(await isTwoStepEnabled(uid))) throw new HttpsError('failed-precondition', 'Two-step verification is not on');
  const resetAt = Timestamp.fromMillis(Date.now() + PIN_RESET_DELAY_MS);
  await pinRef(uid).update({ resetAt });
  await stateRef(uid).set({ twoStepResetAt: resetAt }, { merge: true });
  await recordSecurityEvent(uid, { type: 'pinResetRequested', title: 'PIN reset requested', body: 'Your PIN will be cleared in 7 days unless you cancel.', alert: true });
  return { resetAt: resetAt.toMillis() };
});

export const cancelPinReset = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  if ((await pinRef(uid).get()).exists) await pinRef(uid).update({ resetAt: null });
  await stateRef(uid).set({ twoStepResetAt: FieldValue.delete() }, { merge: true });
  return { ok: true };
});
