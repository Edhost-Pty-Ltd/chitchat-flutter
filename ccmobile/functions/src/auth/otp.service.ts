// ─── OTP challenges ──────────────────────────────────────────────────────────
// otpChallenges/{id} is written and read ONLY here (rules deny all client
// access). The plain code is never stored: only HMAC(pepper, id:code).
import { randomInt, randomUUID } from 'node:crypto';
import { HttpsError } from 'firebase-functions/v2/https';
import { Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import {
  OTP_ALLOWED_REGIONS,
  OTP_MAX_ATTEMPTS,
  OTP_PEPPER,
  OTP_TEST_NUMBERS,
  OTP_TTL_SECONDS,
  type AppVariant,
} from '../config/environment';
import { consumeRateLimit, hmac, safeEqualHex, sha256 } from '../security/security.service';
import { log, maskPhone } from '../utils/logger';
import { otpMessage, smsProvider } from './sms';

export type OtpPurpose = 'signIn' | 'changeNumber';

interface ChallengeDoc {
  phone: string;
  purpose: OtpPurpose;
  app: AppVariant;
  uid: string | null;
  codeHash: string;
  attempts: number;
  consumed: boolean;
  createdAt: Timestamp;
  expiresAt: Timestamp;
}

const RESEND_AFTER_SECONDS = 30;

function testCodes(): Map<string, string> {
  const map = new Map<string, string>();
  for (const pair of OTP_TEST_NUMBERS.value().split(',')) {
    const [phone, code] = pair.split(':').map((s) => s.trim());
    if (phone && code && /^\d{6}$/.test(code)) map.set(phone, code);
  }
  return map;
}

function pepper(): string {
  const value = OTP_PEPPER.value();
  if (!value || value.length < 16) {
    throw new HttpsError('failed-precondition', 'Verification is not configured on the server');
  }
  return value;
}

export async function createChallenge(input: {
  phone: string;
  region: string | undefined;
  purpose: OtpPurpose;
  app: AppVariant;
  uid: string | null;
  ip: string;
}): Promise<{ challengeId: string; expiresAt: number; resendAfterSeconds: number }> {
  const allowed = OTP_ALLOWED_REGIONS.value().split(',').map((r) => r.trim().toUpperCase());
  if (!input.region || !allowed.includes(input.region)) {
    throw new HttpsError('failed-precondition', 'SMS verification is not available for this country yet');
  }

  // Per number: one code every 30 s and 5 per hour. Per IP: 20 per hour.
  await consumeRateLimit(`otp:phone:30s:${input.phone}`, 1, RESEND_AFTER_SECONDS);
  await consumeRateLimit(`otp:phone:1h:${input.phone}`, 5, 3600);
  await consumeRateLimit(`otp:ip:1h:${input.ip}`, 20, 3600);

  const fixed = testCodes().get(input.phone);
  const code = fixed ?? String(randomInt(0, 1_000_000)).padStart(6, '0');
  const challengeId = randomUUID();
  const now = Date.now();
  const expiresAt = now + OTP_TTL_SECONDS.value() * 1000;

  const doc: ChallengeDoc = {
    phone: input.phone,
    purpose: input.purpose,
    app: input.app,
    uid: input.uid,
    codeHash: hmac(pepper(), `${challengeId}:${code}`),
    attempts: 0,
    consumed: false,
    createdAt: Timestamp.fromMillis(now),
    expiresAt: Timestamp.fromMillis(expiresAt),
  };
  await db.collection('otpChallenges').doc(challengeId).set(doc);

  if (fixed) {
    log.warn('OTP test number used; no SMS sent', { phone: maskPhone(input.phone), purpose: input.purpose });
  } else {
    const appName = input.app === 'business' ? 'ChitChat Business' : 'ChitChat';
    const provider = smsProvider();
    try {
      await provider.send(input.phone, otpMessage(code, appName));
    } catch (err) {
      log.error('SMS send failed', { provider: provider.name, phone: maskPhone(input.phone), err: String(err) });
      await db.collection('otpChallenges').doc(challengeId).delete();
      throw new HttpsError('unavailable', 'We could not send the SMS. Please try again shortly.');
    }
  }
  return { challengeId, expiresAt, resendAfterSeconds: RESEND_AFTER_SECONDS };
}

/** Check a code. Consumes the challenge on success; counts failed attempts. */
export async function verifyChallenge(challengeId: string, code: string): Promise<ChallengeDoc> {
  const ref = db.collection('otpChallenges').doc(challengeId);
  const max = OTP_MAX_ATTEMPTS.value();
  const key = pepper();
  const outcome = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return { error: 'not-found' as const };
    const data = snap.data() as ChallengeDoc;
    if (data.consumed) return { error: 'consumed' as const };
    if (data.expiresAt.toMillis() < Date.now()) return { error: 'expired' as const };
    if (data.attempts >= max) return { error: 'locked' as const };
    const ok = safeEqualHex(data.codeHash, hmac(key, `${challengeId}:${code}`));
    if (!ok) {
      tx.update(ref, { attempts: data.attempts + 1 });
      return { error: 'mismatch' as const, remaining: max - data.attempts - 1 };
    }
    tx.update(ref, { consumed: true, consumedAt: Timestamp.now() });
    return { data };
  });

  if ('data' in outcome && outcome.data) return outcome.data;
  switch (outcome.error) {
    case 'not-found':
    case 'consumed':
      throw new HttpsError('not-found', 'This code is no longer valid. Request a new one.');
    case 'expired':
      throw new HttpsError('deadline-exceeded', 'This code has expired. Request a new one.');
    case 'locked':
      throw new HttpsError('resource-exhausted', 'Too many wrong codes. Request a new one.');
    default:
      throw new HttpsError('invalid-argument', 'Incorrect code', {
        remainingAttempts: 'remaining' in outcome ? outcome.remaining : 0,
      });
  }
}

export function ipBucket(rawIp: string | undefined): string {
  return sha256(rawIp ?? 'unknown');
}
