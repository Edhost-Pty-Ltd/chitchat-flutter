// ─── Which sessions may use the app ──────────────────────────────────────────
// Mirrors the RN server (gateway.ts / me.ts):
//   • a phone sign-in is locked until the login face check passed for that
//     exact sign-in (the ID token's auth_time), unless it is exempt;
//   • a companion (linked device) acts as its owner and skips the face step,
//     but stops working as soon as the owner removes it.
// firestore.rules and storage.rules apply the same checks (sessionOk()).
import { HttpsError } from 'firebase-functions/v2/https';
import { db } from '../config/firebase_admin';

/** Persistent custom claim: auth_time values of face-verified sign-ins (newest last). */
export const FACE_SESSIONS_CLAIM = 'faceSessions';
/** How many verified sign-ins to remember (one per primary phone). */
export const MAX_FACE_SESSIONS = 10;
/**
 * Developer claim on a custom token: this sign-in needs no face check
 * (exempt test number, FACE_LOGIN_REQUIRED=false, or a session that was
 * already verified and only re-signed in after a number change).
 */
export const FACE_OK_CLAIM = 'faceOk';

interface TokenLike {
  [key: string]: unknown;
  auth_time?: number;
}

export function isCompanionToken(token: TokenLike): boolean {
  return token.companion === true;
}

export function isFaceVerified(token: TokenLike): boolean {
  if (token[FACE_OK_CLAIM] === true) return true;
  const sessions = token[FACE_SESSIONS_CLAIM];
  return Array.isArray(sessions) && typeof token.auth_time === 'number' && sessions.includes(token.auth_time);
}

// Companion status is read on every callable; cache it briefly per instance.
const companionCache = new Map<string, { active: boolean; at: number }>();
const COMPANION_CACHE_MS = 10_000;

export async function isCompanionActive(ownerUid: string, deviceId: string): Promise<boolean> {
  const key = `${ownerUid}/${deviceId}`;
  const hit = companionCache.get(key);
  if (hit && Date.now() - hit.at < COMPANION_CACHE_MS) return hit.active;
  const snap = await db.collection('users').doc(ownerUid).collection('linkedDevices').doc(deviceId).get();
  const active = snap.exists && snap.get('isCompanion') === true;
  companionCache.set(key, { active, at: Date.now() });
  return active;
}

export function forgetCompanion(ownerUid: string, deviceId: string): void {
  companionCache.delete(`${ownerUid}/${deviceId}`);
}

export async function assertSessionAllowed(uid: string, token: TokenLike): Promise<void> {
  if (isCompanionToken(token)) {
    const deviceId = typeof token.deviceId === 'string' ? token.deviceId : '';
    if (!deviceId || !(await isCompanionActive(uid, deviceId))) {
      // Same code the RN verifier returned, so the app signs the device out.
      throw new HttpsError('unauthenticated', 'This device was removed', { code: 'AUTH_TOKEN_REVOKED' });
    }
    return;
  }
  if (!isFaceVerified(token)) {
    throw new HttpsError('permission-denied', 'Verify your face to continue', { code: 'FACE_LOGIN_REQUIRED' });
  }
}
