// ─── Phone sign-in with a custom OTP ─────────────────────────────────────────
//   1. requestOtp(phone)         -> SMS sent, challengeId returned
//   2. verifyOtp(challengeId,code)-> Firebase custom token for that phone's uid
//   3. app: signInWithCustomToken(token)
// The uid is the phone's existing Firebase Auth account when there is one, so
// people who signed up in the React Native app keep the same identity.
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue } from 'firebase-admin/firestore';
import { z } from 'zod';
import { auth, db } from '../config/firebase_admin';
import {
  OTP_PEPPER,
  REGION,
  BULKSMS_TOKEN_ID,
  BULKSMS_TOKEN_SECRET,
  FACE_LOGIN_REQUIRED,
  FACE_LOGIN_EXEMPT_PHONES,
} from '../config/environment';
import { FACE_OK_CLAIM, forgetCompanion } from './session_gate';
import { appVariantSchema, normalizePhone, parse, requirePrimaryDevice, requireUid } from '../utils/validators';
import { log, maskPhone } from '../utils/logger';
import { createChallenge, ipBucket, verifyChallenge } from './otp.service';
import { createPinTicket, isTwoStepEnabled } from '../security/twostep.service';

const SMS_SECRETS = [OTP_PEPPER, BULKSMS_TOKEN_ID, BULKSMS_TOKEN_SECRET];

const requestSchema = z.object({
  phone: z.string().min(5).max(20),
  app: appVariantSchema,
  purpose: z.enum(['signIn', 'changeNumber']).default('signIn'),
  web: z.boolean().default(false),
});

export const requestOtp = onCall(
  { region: REGION, secrets: SMS_SECRETS, enforceAppCheck: false, maxInstances: 20 },
  async (request) => {
    const input = parse(requestSchema, request.data);
    const { e164, region } = normalizePhone(input.phone);
    let uid: string | null = null;
    if (input.purpose === 'changeNumber') {
      uid = await requireUid(request);
      requirePrimaryDevice(request);
      const taken = await db.collection('phoneIndex').doc(e164).get();
      if (taken.exists && taken.get('uid') !== uid) {
        throw new HttpsError('already-exists', 'Another account already uses this number');
      }
    }
    const result = await createChallenge({
      phone: e164,
      region,
      purpose: input.purpose,
      app: input.app,
      uid,
      ip: ipBucket(request.rawRequest.ip),
      appOnly: input.web && input.purpose === 'signIn',
    });
    log.info('OTP requested', { phone: maskPhone(e164), purpose: input.purpose, app: input.app });
    return { ...result, phone: e164 };
  },
);

const verifySchema = z.object({
  challengeId: z.string().uuid(),
  code: z.string().regex(/^\d{6}$/),
  web: z
    .object({
      deviceId: z.string().regex(/^[A-Za-z0-9._:-]{1,128}$/),
      deviceName: z.string().max(80).optional(),
      os: z.string().max(40).optional(),
    })
    .optional(),
});

export const verifyOtp = onCall({ region: REGION, secrets: [OTP_PEPPER], maxInstances: 20 }, async (request) => {
  const input = parse(verifySchema, request.data);
  const challenge = await verifyChallenge(input.challengeId, input.code);
  if (challenge.purpose !== 'signIn') {
    throw new HttpsError('failed-precondition', 'Use confirmNumberChange for this code');
  }

  let uid: string;
  let isNewAuthUser = false;
  try {
    uid = (await auth.getUserByPhoneNumber(challenge.phone)).uid;
  } catch (err) {
        if ((err as { code?: string }).code !== 'auth/user-not-found') throw err;
    try {
      uid = (await auth.createUser({ phoneNumber: challenge.phone })).uid;
      isNewAuthUser = true;
    } catch (createErr) {
      // Two verifications for the same new number at once: the other one
      // created the account a moment ago, so use it.
      if ((createErr as { code?: string }).code !== 'auth/phone-number-already-exists') throw createErr;
      uid = (await auth.getUserByPhoneNumber(challenge.phone)).uid;
    }
  }

  const profile = await db.collection('users').doc(uid).get();
  if (input.web) {
    // Browser session: only for codes delivered inside the app, existing
    // accounts without a PIN. It is a companion session, so no face check.
    if (challenge.web !== true) {
      throw new HttpsError('failed-precondition', 'Request a new code from the web page.');
    }
    if (!profile.exists) {
      throw new HttpsError('failed-precondition', 'Create your ChitChat account in the app first.');
    }
    if (await isTwoStepEnabled(uid)) {
      throw new HttpsError('failed-precondition', 'Two-step verification is on. Link this browser from the app instead.');
    }
    const appClaim = (profile.get('registeredApp') ?? profile.get('activeApp') ?? 'messenger') as string;
    await db.collection('users').doc(uid).collection('linkedDevices').doc(input.web.deviceId).set(
      {
        name: input.web.deviceName ?? 'Web browser',
        type: 'web',
        os: input.web.os ?? '',
        platform: 'web',
        isCompanion: true,
        linkedAt: FieldValue.serverTimestamp(),
        lastActiveAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );
    forgetCompanion(uid, input.web.deviceId);
    const webToken = await auth.createCustomToken(uid, { companion: true, deviceId: input.web.deviceId, app: appClaim });
    log.info('OTP verified (web companion)', { phone: maskPhone(challenge.phone) });
    return { customToken: webToken, uid, hasProfile: true, phone: challenge.phone, faceRequired: false, pinRequired: false, pinTicket: null };
  }

  // ── App-variant enforcement ──────────────────────────────────────────────
  // On every sign-in (not only on first registration) we update the user
  // document so that:
  //   1. accountType always matches the app they are signing into.
  //   2. registeredApp is set so businessFor() can bootstrap the dashboard
  //      even if accountType was written as 'personal' by an earlier session.
  //   3. activeApp records which app this user is currently signed into.
  //
  // One phone number, one app at a time rule is enforced here server-side:
  // the custom-token claim carries `app`, which the session gate and
  // businessFor() read. Any session using a token from the other app becomes
  // unauthorised the moment they re-sign-in here because the Firestore rules
  // read activeApp and the new token carries a different app claim.
  if (profile.exists) {
    const isBusiness = challenge.app === 'business';
    const updatePayload: Record<string, unknown> = {
      activeApp: challenge.app,
      registeredApp: challenge.app,
      updatedAt: FieldValue.serverTimestamp(),
    };
    // The account is the kind of the app it signed in to: Business shows the
    // catalog, shop and business profile to others; Messenger shows a personal
    // profile. The business details and catalog stay stored, so they come
    // back the next time this number signs in to Business.
    if (!isBusiness && profile.get('accountType') === 'business') {
      updatePayload['accountType'] = 'personal';
    }
    if (isBusiness) {
      updatePayload['accountType'] = 'business';
      // If the business sub-object is missing (Messenger-registered user opening Business),
      // seed it so the auto-responder, work schedule etc. have somewhere to live.
      if (!profile.get('business')) {
        const displayName = profile.get('displayName') as string | undefined ?? 'My Business';
        updatePayload['business'] = {
          name: displayName,
          email: null,
          website: null,
          industry: null,
          address: null,
          timezone: 'Africa/Johannesburg',
          workSchedule: null,
          autoResponder: { enabled: false, message: '' },
        };
      }
    }
    await db.collection('users').doc(uid).update(updatePayload);
  }

  const faceExempt = isFaceLoginExempt(challenge.phone);
  // Two-step verification: no token until the PIN is right (verifyTwoStepPin).
  // Only for existing accounts; a brand new number has no PIN yet.
  if (profile.exists && (await isTwoStepEnabled(uid))) {
    const pinTicket = await createPinTicket({ uid, app: challenge.app, phone: challenge.phone, faceExempt });
    log.info('OTP verified, PIN required', { phone: maskPhone(challenge.phone) });
    return { customToken: null, pinRequired: true, pinTicket, uid, hasProfile: true, phone: challenge.phone, faceRequired: !faceExempt };
  }
  const customToken = await auth.createCustomToken(uid, {
    app: challenge.app,
    ...(faceExempt ? { [FACE_OK_CLAIM]: true } : {}),
  });
  log.info('OTP verified', { phone: maskPhone(challenge.phone), isNewAuthUser, hasProfile: profile.exists, faceExempt });
  return {
    customToken,
    uid,
    hasProfile: profile.exists,
    phone: challenge.phone,
    // The app goes to the face step next unless this is false.
    faceRequired: !faceExempt,
    pinRequired: false,
    pinTicket: null,
  };
});

/**
 * Switch the current session to a different app variant without OTP.
 * Only valid when the caller is already signed in as the primary device
 * (not a companion). Issues a fresh custom token carrying the new app claim
 * so the Flutter app can call signInWithCustomToken and pick up the change.
 *
 * This replaces the full OTP round-trip when "Continue with this number" is
 * tapped on a phone that already has an active session.
 */
export const switchApp = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const input = parse(z.object({ app: appVariantSchema }).strict(), request.data);
  const targetApp = input.app;

  const profile = await db.collection('users').doc(uid).get();
  if (!profile.exists) {
    throw new HttpsError('not-found', 'Complete your profile before switching apps');
  }

  const isBusiness = targetApp === 'business';
  const updatePayload: Record<string, unknown> = {
    activeApp: targetApp,
    registeredApp: targetApp,
    updatedAt: FieldValue.serverTimestamp(),
  };
  if (!isBusiness && profile.get('accountType') === 'business') {
    updatePayload['accountType'] = 'personal';
  }
  if (isBusiness) {
    updatePayload['accountType'] = 'business';
    if (!profile.get('business')) {
      const displayName = profile.get('displayName') as string | undefined ?? 'My Business';
      updatePayload['business'] = {
        name: displayName, email: null, website: null, industry: null,
        address: null, timezone: 'Africa/Johannesburg',
        workSchedule: null, autoResponder: { enabled: false, message: '' },
      };
    }
  }
  await db.collection('users').doc(uid).update(updatePayload);

  const phone = profile.get('phoneNumber') as string | undefined ?? '';
  const faceExempt = isFaceLoginExempt(phone);
  const customToken = await auth.createCustomToken(uid, {
    app: targetApp,
    ...(faceExempt ? { [FACE_OK_CLAIM]: true } : {}),
  });
  log.info('App switch', { uid, app: targetApp });
  return { customToken, hasProfile: true, phone, faceRequired: !faceExempt };
});

/**
 * Face step skipped when: face login is off globally, or this is a listed
 * exempt number. Exempt numbers are honoured in production too (the App
 * Review team signs in with a demo number and cannot do the face check), so
 * keep that list to the handful of review/test numbers only.
 */
export function isFaceLoginExempt(phone: string): boolean {
  if (!FACE_LOGIN_REQUIRED.value()) return true;
  const normalised = phone.replace(/\s+/g, '');
  return FACE_LOGIN_EXEMPT_PHONES.value()
    .split(',')
    .map((p) => p.replace(/\s+/g, ''))
    .filter(Boolean)
    .includes(normalised);
}

/** Second half of "change number": the code was sent to the NEW number. */
export const confirmNumberChange = onCall({ region: REGION, secrets: [OTP_PEPPER] }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const input = parse(verifySchema, request.data);
  const challenge = await verifyChallenge(input.challengeId, input.code);
  if (challenge.purpose !== 'changeNumber' || challenge.uid !== uid) {
    throw new HttpsError('permission-denied', 'This code was not issued for your account');
  }
  const newPhone = challenge.phone;

  await db.runTransaction(async (tx) => {
    const newIndex = db.collection('phoneIndex').doc(newPhone);
    const userRef = db.collection('users').doc(uid);
    const [indexSnap, userSnap] = await Promise.all([tx.get(newIndex), tx.get(userRef)]);
    if (indexSnap.exists && indexSnap.get('uid') !== uid) {
      throw new HttpsError('already-exists', 'Another account already uses this number');
    }
    const oldPhone = userSnap.get('phoneNumber') as string | undefined;
    if (oldPhone && oldPhone !== newPhone) tx.delete(db.collection('phoneIndex').doc(oldPhone));
    tx.set(newIndex, { uid, updatedAt: FieldValue.serverTimestamp() });
    if (userSnap.exists) tx.update(userRef, { phoneNumber: newPhone, updatedAt: FieldValue.serverTimestamp() });
  });
  await auth.updateUser(uid, { phoneNumber: newPhone });
  // Old sessions keep the old phone_number claim; revoke so every device re-signs in.
  await auth.revokeRefreshTokens(uid);
  // This device signs straight back in (tokens minted after the revocation are valid).
  // This session already passed the face check (requireUid), so the new
  // sign-in carries that over instead of asking for the face again.
  const customToken = await auth.createCustomToken(uid, { app: challenge.app, [FACE_OK_CLAIM]: true });
  log.info('Phone number changed', { uid, phone: maskPhone(newPhone) });
  return { phone: newPhone, customToken };
});
