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
  SMS_DAILY_CAP,
  OTP_TTL_SECONDS,
  type AppVariant,
} from '../config/environment';
import { consumeRateLimit, hmac, safeEqualHex, sha256 } from '../security/security.service';
import { log, maskPhone } from '../utils/logger';
import { otpMessage, smsProvider } from './sms';
import { devicesFor, sendFcm, sendIosAlert } from '../notifications/notifications.service';
import { postOtpAlert } from './alerts_bot';

export type OtpPurpose = 'signIn' | 'changeNumber';

interface ChallengeDoc {
  phone: string;
  purpose: OtpPurpose;
  app: AppVariant;
  uid: string | null;
  codeHash: string;
  attempts: number;
  consumed: boolean;
  web?: boolean;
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
  appOnly?: boolean;
}): Promise<{ challengeId: string; expiresAt: number; resendAfterSeconds: number }> {
  const allowed = OTP_ALLOWED_REGIONS.value().split(',').map((r) => r.trim().toUpperCase());
  if (!input.region || !allowed.includes(input.region)) {
    throw new HttpsError('failed-precondition', 'SMS verification is not available for this country yet');
  }

  // Per number: one code every 30 s and 5 per hour. Per IP: 20 per hour.
  await consumeRateLimit(`otp:phone:30s:${input.phone}`, 1, RESEND_AFTER_SECONDS);
  await consumeRateLimit(`otp:phone:1h:${input.phone}`, 5, 3600);
    // Per IP is a coarse guard only: mobile carriers and office / event Wi-Fi
  // put hundreds of real people behind one address, so the limit is high,
  // sharded (no single hot document) and never blocks if the limiter fails.
  await consumeRateLimit(`otp:ip:1h:${input.ip}`, 300, 3600, { shards: 20, failOpen: true });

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
    ...(input.appOnly ? { web: true } : {}),
    createdAt: Timestamp.fromMillis(now),
    expiresAt: Timestamp.fromMillis(expiresAt),
  };
  await db.collection('otpChallenges').doc(challengeId).set(doc);

  if (fixed) {
    log.warn('OTP test number used; no notification sent', { phone: maskPhone(input.phone), purpose: input.purpose });
  } else {
    const appName = input.app === 'business' ? 'ChitChat Business' : 'ChitChat';

    // Look up registered devices for this phone number.
    const phoneIndex = await db.collection('phoneIndex').doc(input.phone).get();
    const uid = phoneIndex.exists ? (phoneIndex.get('uid') as string | undefined) : undefined;

    let deliveredToApp = false;

    if (uid) {
      // 1. Post the code to the ChitChat Alerts chat — the primary delivery.
      //    The user sees it as a chat message with the code in large spaced digits.
      try {
        await postOtpAlert(uid, code, appName, expiresAt);
        deliveredToApp = true;
        log.info('OTP posted to Alerts chat', { uid, app: input.app });
      } catch (err) {
        log.warn('OTP Alerts chat post failed', { err: String(err) });
      }

      // 2. Also send a push notification so the user is notified immediately
      //    without having to open ChitChat — they can tap it to see the chat.
      if (deliveredToApp) {
                // Every device of this number, in either app: the code is in the
        // Alerts chat, which both ChitChat apps show (signing in to Business
        // while Messenger is the active app must still buzz the phone).
        const appDevices = await devicesFor([uid], { allApps: true });
        if (appDevices.length > 0) {
          const title = `${appName} ✓`;
          const body = `Your verification code: ${code}. Valid 5 min. Open ChitChat Alerts.`;
          const data = { type: 'otp', code, expiresAt: String(expiresAt) };
          try {
            const fcmDevices = appDevices.filter((d) => d.fid);
            if (fcmDevices.length > 0) {
              await sendFcm(fcmDevices, () => ({
                notification: { title, body },
                data,
                android: { priority: 'high', notification: { channelId: 'otp', priority: 'high' } },
              }));
            }
            const iosDevices = appDevices.filter((d) => d.platform === 'ios' && d.apnsToken);
            if (iosDevices.length > 0) {
              await sendIosAlert(iosDevices, { title, body, data });
            }
          } catch (err) {
            log.warn('OTP push failed (code still in Alerts chat)', { err: String(err) });
          }
        }
      }
    }

    // 3. Fall back to SMS only when the user has no registered app device.
    if (!deliveredToApp && input.appOnly) {
      // Web sign-in codes never go by SMS: a SIM swap would hand over the account.
      await db.collection('otpChallenges').doc(challengeId).delete();
      throw new HttpsError('failed-precondition', 'We could not reach ChitChat on your phone. Open the app on your phone and try again.');
    }
        if (!deliveredToApp) {
      try {
        await consumeRateLimit('sms:global:1d', SMS_DAILY_CAP.value(), 86_400, { shards: 50, failOpen: true });
      } catch {
        log.error('SMS daily cap reached', { cap: SMS_DAILY_CAP.value() });
        await db.collection('otpChallenges').doc(challengeId).delete();
        throw new HttpsError('unavailable', 'Too many people are signing up right now. Please try again in a few minutes.');
      }
      const provider = smsProvider();
      try {
        await provider.send(input.phone, otpMessage(code, appName));
        log.info('OTP sent via SMS (no app device found)', { phone: maskPhone(input.phone) });
      } catch (err) {
        log.error('SMS send failed', { provider: provider.name, phone: maskPhone(input.phone), err: String(err) });
        await db.collection('otpChallenges').doc(challengeId).delete();
        throw new HttpsError('unavailable', 'We could not send the verification code. Make sure ChitChat is installed or check your network and try again.');
      }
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
