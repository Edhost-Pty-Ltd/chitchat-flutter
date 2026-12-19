// Shared emulator helpers. Run via `npm run test:emulator`, which starts the
// emulators for project demo-chitchat and sets the *_EMULATOR_HOST variables.
import { deleteApp, initializeApp, type FirebaseApp } from 'firebase/app';
import { connectAuthEmulator, getAuth, signInWithCustomToken } from 'firebase/auth';
import { connectFirestoreEmulator, getFirestore } from 'firebase/firestore';

/** Same named database as the app and the functions. */
export const DATABASE_ID = 'chitchat-za';
import { connectFunctionsEmulator, getFunctions, httpsCallable } from 'firebase/functions';

export const PROJECT_ID = 'demo-chitchat';
export const REGION = 'africa-south1';

let counter = 0;

export interface TestClient {
  app: FirebaseApp;
  uid: string;
  phone: string;
  call<T = any>(name: string, data?: unknown): Promise<T>;
  db: ReturnType<typeof getFirestore>;
  close(): Promise<void>;
}

export function client(name = `c${Date.now()}-${counter++}`) {
  const app = initializeApp({ projectId: PROJECT_ID, apiKey: 'demo-key', appId: 'demo' }, name);
  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
  const db = getFirestore(app, DATABASE_ID);
  connectFirestoreEmulator(db, '127.0.0.1', 8080);
  const fns = getFunctions(app, REGION);
  connectFunctionsEmulator(fns, '127.0.0.1', 5001);
  const call = async <T>(fn: string, data?: unknown): Promise<T> => (await httpsCallable(fns, fn)(data)).data as T;
  return { app, auth, db, call };
}

/** OTP sign-in with an emulator test number (fixed code 123456). */
export async function signedInUser(phone: string, displayName: string, app: 'business' | 'messenger' = 'messenger'): Promise<TestClient> {
  const c = client();
  const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone, app });
  const { customToken } = await c.call<{ customToken: string }>('verifyOtp', { challengeId, code: '123456' });
  const cred = await signInWithCustomToken(c.auth, customToken);
  await cred.user.getIdToken(true);
  await c.call('completeRegistration', { app, displayName, acceptedTermsVersion: '1' });
  return {
    app: c.app,
    uid: cred.user.uid,
    phone,
    db: c.db,
    call: c.call,
    close: () => deleteApp(c.app),
  };
}

export async function waitFor<T>(fn: () => Promise<T | undefined | null | false>, timeoutMs = 15_000): Promise<T> {
  const start = Date.now();
  let last: unknown;
  while (Date.now() - start < timeoutMs) {
    try {
      const v = await fn();
      if (v) return v as T;
    } catch (err) {
      last = err;
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error(`waitFor timed out${last ? `: ${String(last)}` : ''}`);
}

export async function clearEmulators(): Promise<void> {
  await fetch(`http://127.0.0.1:8080/emulator/v1/projects/${PROJECT_ID}/databases/${DATABASE_ID}/documents`, { method: 'DELETE' });
  await fetch(`http://127.0.0.1:9099/emulator/v1/projects/${PROJECT_ID}/accounts`, { method: 'DELETE' });
}
