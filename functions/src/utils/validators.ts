import { HttpsError, type CallableRequest } from 'firebase-functions/v2/https';
import { parsePhoneNumberFromString } from 'libphonenumber-js/max';
import { z } from 'zod';
import { assertSessionAllowed } from '../auth/session_gate';

/** Parse a callable payload with a zod schema; bad input -> invalid-argument. */
export function parse<T extends z.ZodTypeAny>(schema: T, data: unknown): z.infer<T> {
  const result = schema.safeParse(data);
  if (!result.success) {
    const first = result.error.issues[0];
    throw new HttpsError('invalid-argument', first ? `${first.path.join('.') || 'input'}: ${first.message}` : 'Invalid input');
  }
  return result.data;
}

/**
 * The caller's uid for a fully unlocked session: the sign-in passed the face
 * check (or is a linked companion that has not been removed).
 */
export async function requireUid(request: CallableRequest<unknown>): Promise<string> {
  const uid = requireSignedIn(request);
  await assertSessionAllowed(uid, request.auth!.token);
  return uid;
}

/** The caller's uid without the face / companion gate (face + device-link callables). */
export function requireSignedIn(request: CallableRequest<unknown>): string {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Sign in first');
  return uid;
}

/** Companions (linked devices) act as the owner but may not do owner-only actions. */
export function requirePrimaryDevice(request: CallableRequest<unknown>): void {
  if (request.auth?.token?.companion === true) {
    throw new HttpsError('permission-denied', 'This action is only available on your primary device');
  }
}

export interface NormalizedPhone {
  e164: string;
  region: string | undefined;
}

/** Strict E.164 normalisation. Rejects numbers that are not valid mobiles/fixed lines. */
export function normalizePhone(input: string, defaultRegion = 'ZA'): NormalizedPhone {
  const parsed = parsePhoneNumberFromString(input.trim(), defaultRegion as never);
  if (!parsed || !parsed.isValid()) {
    throw new HttpsError('invalid-argument', 'Enter a valid phone number including the country code');
  }
  return { e164: parsed.number, region: parsed.country };
}

/** Lenient version for contact matching: returns null instead of throwing. */
export function tryNormalizePhone(input: string, defaultRegion = 'ZA'): string | null {
  try {
    const parsed = parsePhoneNumberFromString(input.trim(), defaultRegion as never);
    return parsed && parsed.isValid() ? parsed.number : null;
  } catch {
    return null;
  }
}

export const appVariantSchema = z.enum(['business', 'messenger']);
export const idSchema = z.string().min(1).max(128).regex(/^[A-Za-z0-9_\-]+$/);
