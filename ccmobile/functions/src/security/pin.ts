// ─── Two-step verification PIN: hashing and lockout (pure, unit tested) ──────
import { randomBytes, scryptSync, timingSafeEqual, createHmac } from 'node:crypto';

export const PIN_PATTERN = /^\d{6}$/;
/** Wrong PINs allowed in a row before the account is locked for a while. */
export const FREE_ATTEMPTS = 5;
const SCRYPT = { N: 16384, r: 8, p: 1, maxmem: 64 * 1024 * 1024 } as const;

/** scrypt over HMAC(pepper, pin): a leaked database alone cannot brute-force 10^6 PINs. */
export function hashPin(pin: string, pepper: string, salt: Buffer = randomBytes(16)): { hash: string; salt: string } {
  const keyed = createHmac('sha256', pepper).update(pin).digest();
  return { hash: scryptSync(keyed, salt, 32, SCRYPT).toString('hex'), salt: salt.toString('hex') };
}

export function verifyPinHash(pin: string, pepper: string, stored: { hash: string; salt: string }): boolean {
  const { hash } = hashPin(pin, pepper, Buffer.from(stored.salt, 'hex'));
  const a = Buffer.from(hash, 'hex');
  const b = Buffer.from(stored.hash, 'hex');
  return a.length === b.length && timingSafeEqual(a, b);
}

/**
 * Seconds to lock the PIN after the [failed]th wrong try in a row:
 * none for the first five, then 5 minutes, doubling each time, capped at 24 h.
 */
export function lockoutSeconds(failed: number): number {
  if (failed < FREE_ATTEMPTS) return 0;
  return Math.min(5 * 60 * 2 ** (failed - FREE_ATTEMPTS), 24 * 3600);
}

/** "a***@gmail.com" for showing a recovery email back to its owner. */
export function maskEmail(email: string): string {
  const [name, domain] = email.split('@');
  if (!domain) return '***';
  return `${name.slice(0, 1)}***@${domain}`;
}
