// ─── Login face verification ─────────────────────────────────────────────────
// The face match itself runs in the existing Django face service
// (react-native/face_recognition_feat), exactly as in the RN app:
//   app ── liveness on-device ── POST /api/face/verify-login/ (or /register/)
//        <── receipt (HMAC, bound to this sign-in's auth_time)
//   app ── confirmFaceVerification(receipt) ──> here
// This replaces the Node routes POST /me/login-verify and the receipt half of
// POST /me/register. A valid receipt adds the sign-in's auth_time to the
// user's faceSessions claim, which unlocks rules and callables.
import { createHmac, timingSafeEqual } from 'node:crypto';
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { z } from 'zod';
import { auth, db } from '../config/firebase_admin';
import { FACE_VERIFICATION_RECEIPT_SECRET, REGION } from '../config/environment';
import { parse, requireSignedIn } from '../utils/validators';
import { log } from '../utils/logger';
import { FACE_SESSIONS_CLAIM, MAX_FACE_SESSIONS, isCompanionToken } from './session_gate';

export type ReceiptPurpose = 'login_face_verification' | 'self_registration_face_enrollment';

export interface FaceReceipt {
  v: number;
  sub: string;
  purpose: string;
  jti: string;
  iat: number;
  exp: number;
  authTime?: number;
}

function b64urlDecode(s: string): Buffer {
  return Buffer.from(s.replace(/-/g, '+').replace(/_/g, '/'), 'base64');
}

/**
 * Check a Django receipt: base64url(canonical JSON) "." base64url(HMAC-SHA256).
 * Returns the payload, or throws permission-denied. Same checks as the RN
 * Node verifier: signature, version, expiry, and the expected purpose.
 */
export function verifyFaceReceipt(receipt: string, secret: string, nowSec = Math.floor(Date.now() / 1000)): FaceReceipt {
  const denied = () => new HttpsError('permission-denied', 'Face verification could not be confirmed');
  if (!secret || Buffer.byteLength(secret, 'utf8') < 32) {
    log.error('FACE_VERIFICATION_RECEIPT_SECRET is missing or shorter than 32 bytes');
    throw new HttpsError('failed-precondition', 'Face verification is not configured');
  }
  const parts = receipt.split('.');
  if (parts.length !== 2 || !parts[0] || !parts[1]) throw denied();
  const [encoded, signature] = parts;
  const expected = createHmac('sha256', secret).update(encoded, 'ascii').digest();
  const given = b64urlDecode(signature);
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) throw denied();

  let payload: FaceReceipt;
  try {
    payload = JSON.parse(b64urlDecode(encoded).toString('utf8')) as FaceReceipt;
  } catch {
    throw denied();
  }
  if (payload.v !== 1 || typeof payload.sub !== 'string' || typeof payload.jti !== 'string') throw denied();
  if (typeof payload.exp !== 'number' || payload.exp < nowSec) throw denied();
  if (typeof payload.iat !== 'number' || payload.iat > nowSec + 60) throw denied();
  return payload;
}

const confirmSchema = z.object({ receipt: z.string().min(10).max(2048) }).strict();

export const confirmFaceVerification = onCall(
  { region: REGION, secrets: [FACE_VERIFICATION_RECEIPT_SECRET], maxInstances: 20 },
  async (request) => {
    const uid = requireSignedIn(request);
    const token = request.auth!.token;
    if (isCompanionToken(token)) {
      throw new HttpsError('failed-precondition', 'Linked devices do not use face verification');
    }
    const authTime = token.auth_time;
    if (typeof authTime !== 'number' || authTime <= 0) {
      throw new HttpsError('failed-precondition', 'Sign-in time missing from token');
    }
    const { receipt } = parse(confirmSchema, request.data);
    const payload = verifyFaceReceipt(receipt, FACE_VERIFICATION_RECEIPT_SECRET.value());
    if (payload.sub !== uid) throw new HttpsError('permission-denied', 'Face verification could not be confirmed');

    if (payload.purpose === 'login_face_verification') {
      // Bound to the exact sign-in, so it can never unlock a later session.
      if (payload.authTime !== authTime) {
        throw new HttpsError('permission-denied', 'Face verification could not be confirmed');
      }
    } else if (payload.purpose !== 'self_registration_face_enrollment') {
      throw new HttpsError('permission-denied', 'Face verification could not be confirmed');
    }

    // Single use: the receipt id is recorded once (RN: face_login_sessions.receipt_jti).
    const receiptRef = db.collection('faceReceipts').doc(payload.jti);
    try {
      await receiptRef.create({
        uid,
        purpose: payload.purpose,
        authTime,
        usedAt: FieldValue.serverTimestamp(),
        // TTL policy on this field removes the record after the receipt is long dead.
        expiresAt: Timestamp.fromMillis((payload.exp + 24 * 3600) * 1000),
      });
    } catch (err) {
      if ((err as { code?: number }).code === 6) {
        throw new HttpsError('permission-denied', 'Face verification could not be confirmed');
      }
      throw err;
    }

    const user = await auth.getUser(uid);
    const claims = { ...(user.customClaims ?? {}) };
    const prior = Array.isArray(claims[FACE_SESSIONS_CLAIM]) ? (claims[FACE_SESSIONS_CLAIM] as unknown[]) : [];
    const sessions = [...prior.filter((t): t is number => typeof t === 'number' && t !== authTime), authTime].slice(
      -MAX_FACE_SESSIONS,
    );
    claims[FACE_SESSIONS_CLAIM] = sessions;
    await auth.setCustomUserClaims(uid, claims);

    await db
      .collection('users')
      .doc(uid)
      .collection('private')
      .doc('face')
      .set(
        {
          enrolled: true,
          lastVerifiedAt: FieldValue.serverTimestamp(),
          // A report asked for this check (triggers onReportCreated); it is done.
          recheckRequired: false,
          ...(payload.purpose === 'self_registration_face_enrollment' ? { enrolledAt: FieldValue.serverTimestamp() } : {}),
        },
        { merge: true },
      );

    log.info('face verification confirmed', { uid, purpose: payload.purpose });
    // The app must refresh its ID token (getIdToken(true)) to pick up the claim.
    return { ok: true, faceLoginVerified: true };
  },
);
