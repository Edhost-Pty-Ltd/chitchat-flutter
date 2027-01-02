// ─── Rate limiting and hashing ───────────────────────────────────────────────
import { createHash, createHmac, timingSafeEqual } from 'node:crypto';
import { HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { log } from '../utils/logger';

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

export interface RateLimitOptions {
  /**
   * Split a busy bucket over this many documents (each gets limit/shards) so
   * a burst on one key, e.g. many people behind one carrier IP, does not
   * fight over a single document. Approximate by design.
   */
  shards?: number;
  /**
   * Let the request through if the limiter itself fails (contention or a
   * Firestore hiccup). Only for coarse, secondary limits; never for the
   * per-number / per-account limits that stop abuse of one target.
   */
  failOpen?: boolean;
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
  options: RateLimitOptions = {},
): Promise<void> {
  const shards = Math.max(1, Math.floor(options.shards ?? 1));
  const shardKey = shards > 1 ? `${key}#${Math.floor(Math.random() * shards)}` : key;
  const shardLimit = shards > 1 ? Math.max(1, Math.ceil(limit / shards)) : limit;
  let retryAfter = 0;
  try {
    retryAfter = await checkWindow(shardKey, shardLimit, windowSeconds);
  } catch (err) {
    if (!options.failOpen) throw err;
    log.warn('rate limiter failed open', { err: String(err) });
    return;
  }
  if (retryAfter > 0) {
    throw new HttpsError('resource-exhausted', `Too many attempts. Try again in ${retryAfter}s`, {
      retryAfterSeconds: retryAfter,
    });
  }
}

async function checkWindow(key: string, limit: number, windowSeconds: number): Promise<number> {
  const ref = db.collection('rateLimits').doc(sha256(key));
  const now = Date.now();
  return db.runTransaction(async (tx) => {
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
}
