// 100 people tap "Sign up" in the same second, all behind one IP (a launch
// event's Wi-Fi or a mobile carrier's shared address): every one of them
// must get a code, verify it and finish registration.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { signInWithCustomToken } from 'firebase/auth';
import { deleteApp } from 'firebase/app';
import { initializeApp as adminApp, getApps } from 'firebase-admin/app';
import { getFirestore as adminFirestore } from 'firebase-admin/firestore';
import { client, clearEmulators, DATABASE_ID, PROJECT_ID } from './helpers';

const N = 100;
const phones = Array.from({ length: N }, (_, i) => `+2782100${String(i).padStart(4, '0')}`);
const apps: ReturnType<typeof client>[] = [];

const admin = () => {
  if (!getApps().length) adminApp({ projectId: PROJECT_ID });
  return adminFirestore(DATABASE_ID);
};

beforeAll(async () => {
  await clearEmulators();
});

afterAll(async () => {
  await Promise.all(apps.map((c) => deleteApp(c.app).catch(() => undefined)));
});

type Result = { ok: true; ms: number; c: ReturnType<typeof client> } | { ok: false; step: string; error: string };
const fail = (step: string, e: unknown): Result => ({
  ok: false, step, error: `${(e as { code?: string }).code ?? ''} ${(e as Error).message ?? e}`,
});

/** Code request, verification and sign-in: all 100 at the same instant. */
async function verify(phone: string, i: number): Promise<Result> {
  const c = client(`burst-${i}`);
  apps.push(c);
  const started = Date.now();
  let step = 'requestOtp';
  try {
    const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone, app: i % 2 ? 'business' : 'messenger' });
    step = 'verifyOtp';
    const { customToken } = await c.call<{ customToken: string }>('verifyOtp', { challengeId, code: '123456' });
    step = 'signIn';
    const cred = await signInWithCustomToken(c.auth, customToken);
    await cred.user.getIdToken(true);
    return { ok: true, ms: Date.now() - started, c };
  } catch (e) {
    return fail(step, e);
  }
}

describe('signup burst', () => {
  it(`${N} simultaneous sign-ups from one IP all succeed`, async () => {
    const results = await Promise.all(phones.map((p, i) => verify(p, i)));
    const failed = results.filter((r) => !r.ok);
    if (failed.length) console.log('failures', failed.slice(0, 10));
    const ok = results.filter((r): r is Extract<Result, { ok: true }> => r.ok);
    const times = ok.map((r) => r.ms).sort((a, b) => a - b);
    console.log(`verified ${times.length}/${N}, p50 ${times[Math.floor(times.length / 2)]} ms, p95 ${times[Math.floor(times.length * 0.95)]} ms`);
    expect(failed).toEqual([]);

    // Registration: in waves of 25, because the local functions emulator runs
    // one Node process per concurrent request (production serves 80 per
    // instance and adds instances), and 300 processes exhaust a laptop.
    const regFailed: Result[] = [];
    for (let w = 0; w < ok.length; w += 25) {
      const wave = await Promise.all(ok.slice(w, w + 25).map(async (r, k) => {
        try {
          await r.c.call('completeRegistration', { app: (w + k) % 2 ? 'business' : 'messenger', displayName: `Burst ${w + k}`, acceptedTermsVersion: '1' });
          return null;
        } catch (e) {
          return fail('completeRegistration', e);
        }
      }));
      regFailed.push(...wave.filter((x): x is Result => x !== null));
    }
    if (regFailed.length) console.log('registration failures', regFailed.slice(0, 10));
    expect(regFailed).toEqual([]);

    // Every account exists once, with its phone index.
    const db = admin();
    const index = await db.getAll(...phones.map((p) => db.collection('phoneIndex').doc(p)));
    expect(index.filter((s) => s.exists)).toHaveLength(N);
    const uids = new Set(index.map((s) => s.get('uid') as string));
    expect(uids.size).toBe(N);
  }, 180_000);
});
