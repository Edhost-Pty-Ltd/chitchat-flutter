// ─── Rate limiting and hashing ───────────────────────────────────────────────
import { createHash, createHmac, timingSafeEqual } from 'node:crypto';
import { HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';

/** SHA-256 hex, for non-secret keys (rate-limit buckets, IPs). */
export function sha256(value: string): string {
  return createHash('sha256').update(value).digest('hex');
}

/** HMAC-SHA256 hex with a secret pepper (OTP codes at rest). */
export function hmac(pepper: string, value: string): string {
  return createHmac('sha256', pepper).update(value).digest('hex');
}

export function safeEqualHex(a: string, b: string): boolean {
  const ab = Buffer.from(a, 'hex');
  const bb = Buffer.from(b, 'hex');
  return ab.length === bb.length && timingSafeEqual(ab, bb);
}

/**
 * Fixed-window rate limit stored in Firestore (`rateLimits/{bucket}`), checked
 * and incremented in one transaction so concurrent requests cannot overshoot.
 * Throws resource-exhausted with the seconds to wait.
 */
export async function consumeRateLimit(
  key: string,
  limit: number,
  windowSeconds: number,
): Promise<void> {
  const ref = db.collection('rateLimits').doc(sha256(key));
  const now = Date.now();
  const retryAfter = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const data = snap.data() as { windowStart?: Timestamp; count?: number } | undefined;
    const start = data?.windowStart?.toMillis() ?? 0;
    if (!data || now - start >= windowSeconds * 1000) {
      tx.set(ref, {
        windowStart: Timestamp.fromMillis(now),
        count: 1,
        expiresAt: Timestamp.fromMillis(now + windowSeconds * 1000 * 2),
      });
      return 0;
    }
    if ((data.count ?? 0) >= limit) {
      return Math.ceil((start + windowSeconds * 1000 - now) / 1000);
    }
    tx.update(ref, { count: FieldValue.increment(1) });
    return 0;
  });
  if (retryAfter > 0) {
    throw new HttpsError('resource-exhausted', `Too many attempts. Try again in ${retryAfter}s`, {
      retryAfterSeconds: retryAfter,
    });
  }
}
