'use client';
// ─── Web sessions: QR companion sign-in, phone OTP sign-in, and guests ───────
// Phone OTP: user enters their number → server sends push to their ChitChat
// app → code appears as a notification → user types it on the web → server
// verifies and issues a custom token.
// QR sign-in: the browser asks for a link (anonymous session +
// createDeviceLink), shows chitchat://link/<id> as a QR code, the phone scans
// and approves it (claimDeviceLink), and the browser collects a one-time
// custom token (getDeviceLink) for the owner's account as a companion.
// Guests: an anonymous Firebase session only; they reach a meeting through
// the access code and waiting room (functions meetings.service.ts).
import { useEffect, useState } from 'react';
import { onIdTokenChanged, signInAnonymously, signInWithCustomToken, signOut as fbSignOut, type User } from 'firebase/auth';
import { call, firebase } from '@chitchat/firebase';
import { LINK_TTL_MS, describeBrowser, displayCode, prettyCode, qrPayload, randomHex } from './link';

export * from './link';

export type AppVariant = 'messenger' | 'business';

export type Session =
  | { status: 'loading' }
  | { status: 'signed-out' }
  | { status: 'guest'; uid: string; user: User }
  | { status: 'user'; uid: string; user: User; app: AppVariant; displayName: string | null };

const DEVICE_KEY = 'cc_web_device_id';

/** Stable per browser, like the Flutter stableDeviceId. */
export function browserDeviceId(): string {
  let id = localStorage.getItem(DEVICE_KEY);
  if (!id) {
    id = `web-${randomHex(12)}`;
    localStorage.setItem(DEVICE_KEY, id);
  }
  return id;
}

export function useSession(): Session {
  const [session, setSession] = useState<Session>({ status: 'loading' });
  useEffect(() => {
    const { auth } = firebase();
    return onIdTokenChanged(auth, async (user) => {
      if (!user) return setSession({ status: 'signed-out' });
      if (user.isAnonymous) return setSession({ status: 'guest', uid: user.uid, user });
      const claims = (await user.getIdTokenResult()).claims;
      setSession({
        status: 'user',
        uid: user.uid,
        user,
        app: claims.app === 'business' ? 'business' : 'messenger',
        displayName: user.displayName,
      });
    });
  }, []);
  return session;
}

/** A guest session (anonymous), reusing one this browser already has. */
export async function ensureGuest(): Promise<User> {
  const { auth } = firebase();
  await auth.authStateReady();
  if (auth.currentUser) return auth.currentUser;
  return (await signInAnonymously(auth)).user;
}

export async function signOut(): Promise<void> {
  await fbSignOut(firebase().auth);
}

export interface LinkRequest {
  requestId: string;
  code: string;
  prettyCode: string;
  qr: string;
  expiresAt: number;
}

/** Start a QR sign-in. Needs an anonymous session (created here). */
export async function createLinkRequest(): Promise<LinkRequest> {
  const { auth } = firebase();
  await auth.authStateReady();
  if (!auth.currentUser?.isAnonymous) {
    if (auth.currentUser) await fbSignOut(auth);
    await signInAnonymously(auth);
  }
  const { name, os } = describeBrowser(navigator.userAgent);
  const request = { requestId: randomHex(32), code: displayCode(10) };
  await call('createDeviceLink', {
    requestId: request.requestId,
    displayCode: request.code,
    deviceId: browserDeviceId(),
    deviceName: name,
    deviceType: 'web',
    os,
    platform: 'web',
    // The phone that scans decides Messenger or Business (getDeviceLink ownerApp).
    app: 'messenger',
  });
  return {
    ...request,
    prettyCode: prettyCode(request.code),
    qr: qrPayload(request.requestId),
    expiresAt: Date.now() + LINK_TTL_MS,
  };
}

export type LinkPoll = { state: 'pending' } | { state: 'expired' } | { state: 'signed-in' };

/** One poll. Once approved, signs in as the owner's companion and registers this browser. */
export async function pollLinkRequest(requestId: string): Promise<LinkPoll> {
  const r = await call<{ requestId: string }, { consumed: boolean; expired: boolean; customToken: string | null }>(
    'getDeviceLink',
    { requestId },
  );
  if (r.expired) return { state: 'expired' };
  if (!r.consumed || !r.customToken) return { state: 'pending' };
  const { auth } = firebase();
  await signInWithCustomToken(auth, r.customToken);
  const { name, os } = describeBrowser(navigator.userAgent);
  await call('registerDevice', { deviceId: browserDeviceId(), name, type: 'web', os, platform: 'web' }).catch(() => undefined);
  return { state: 'signed-in' };
}

/** `#signin=<code>` from the app's "Open in browser" (functions createMeetingSignInLink). */
export function takeSignInCode(): string | null {
  if (typeof window === 'undefined') return null;
  const m = window.location.hash.match(/(?:^#|&)signin=([A-Za-z0-9_-]{43})/);
  if (!m) return null;
  // Out of the address bar and history straight away.
  history.replaceState(null, '', window.location.pathname + window.location.search);
  return m[1];
}

/** Redeem the one-time code: this browser signs in as the user's linked device. */
export async function redeemSignInCode(code: string): Promise<void> {
  const { auth } = firebase();
  const { name, os } = describeBrowser(navigator.userAgent);
  const r = await call<object, { customToken: string }>('redeemMeetingSignInLink', {
    code, deviceId: browserDeviceId(), deviceName: name, os,
  });
  await signInWithCustomToken(auth, r.customToken);
  await call('registerDevice', { deviceId: browserDeviceId(), name, type: 'web', os, platform: 'web' }).catch(() => undefined);
}

let fromUrl: Promise<boolean> | null = null;

/** Once per page load: redeem a `#signin=` code if the URL has one. True when it signed in. */
export function signInFromUrl(): Promise<boolean> {
  if (!fromUrl) {
    const code = takeSignInCode();
    fromUrl = code ? redeemSignInCode(code).then(() => true) : Promise.resolve(false);
  }
  return fromUrl;
}

// ── Phone OTP sign-in (push notification to ChitChat app) ────────────────────

export interface OtpChallenge {
  challengeId: string;
  phone: string;
  expiresAt: number;   // ms since epoch
  resendAfterSeconds: number;
}

/**
 * Ask the server to send a 6-digit code to the user's ChitChat app via push.
 * Falls back to SMS when no device is registered for that number.
 */
export async function requestOtp(phone: string, app: 'messenger' | 'business' = 'messenger'): Promise<OtpChallenge> {
  const r = await call<object, { challengeId: string; phone: string; expiresAt: number; resendAfterSeconds: number }>(
    'requestOtp', { phone, app, web: true },
  );
  return { challengeId: r.challengeId, phone: r.phone, expiresAt: r.expiresAt, resendAfterSeconds: r.resendAfterSeconds };
}

/**
 * Verify the 6-digit code the user typed. On success signs the browser in
 * as a companion of the ChitChat account that owns that phone number.
 * Returns false when the account has no profile yet (first-time registration).
 */
export async function verifyOtp(challenge: OtpChallenge, code: string): Promise<{ hasProfile: boolean }> {
  const { name: deviceName, os: deviceOs } = describeBrowser(navigator.userAgent);
  const r = await call<object, { customToken?: string; hasProfile: boolean; phone: string; faceRequired: boolean }>(
    'verifyOtp',
    { challengeId: challenge.challengeId, code, web: { deviceId: browserDeviceId(), deviceName, os: deviceOs } },
  );
  if (!r.customToken) throw new Error('Verification did not return a sign-in token. Please try again.');
  const { auth } = firebase();
  await signInWithCustomToken(auth, r.customToken);
  const { name, os } = describeBrowser(navigator.userAgent);
  await call('registerDevice', { deviceId: browserDeviceId(), name, type: 'web', os, platform: 'web' }).catch(() => undefined);
  return { hasProfile: r.hasProfile };
}
