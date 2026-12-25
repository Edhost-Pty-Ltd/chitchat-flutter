// ─── Firebase client for the ChitChat web apps ──────────────────────────────
// Same project, named Firestore database and functions region as the Flutter
// apps (ccmobile/lib/app/bootstrap.dart). Browser only.
import { getApp, getApps, initializeApp, type FirebaseApp, type FirebaseOptions } from 'firebase/app';
import { getAuth, type Auth } from 'firebase/auth';
import { getFirestore, type Firestore } from 'firebase/firestore';
import { getFunctions, httpsCallable, type Functions } from 'firebase/functions';
import { getDownloadURL, getStorage, ref } from 'firebase/storage';

/** ccmobile/functions/src/config/environment.ts FIRESTORE_DATABASE_ID. */
export const FIRESTORE_DATABASE_ID = 'chitchat-za';
export const FUNCTIONS_REGION = process.env.NEXT_PUBLIC_FUNCTIONS_REGION ?? 'africa-south1';

/** Each NEXT_PUBLIC_ variable is written out literally so Next.js inlines it. */
export function firebaseOptions(): FirebaseOptions {
  const options = {
    apiKey: process.env.NEXT_PUBLIC_FIREBASE_API_KEY,
    authDomain: process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN,
    projectId: process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID,
    storageBucket: process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET,
    messagingSenderId: process.env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID,
    appId: process.env.NEXT_PUBLIC_FIREBASE_APP_ID,
  };
  const missing = Object.entries(options).filter(([, v]) => !v).map(([k]) => k);
  if (missing.length > 0) {
    throw new Error(`Firebase is not configured: set NEXT_PUBLIC_FIREBASE_* (missing ${missing.join(', ')}). See .env.example.`);
  }
  return options as FirebaseOptions;
}

export interface FirebaseClients {
  app: FirebaseApp;
  auth: Auth;
  db: Firestore;
  functions: Functions;
}

let clients: FirebaseClients | null = null;

export function firebase(): FirebaseClients {
  if (typeof window === 'undefined') throw new Error('The Firebase client runs in the browser only');
  if (clients) return clients;
  const app = getApps().length > 0 ? getApp() : initializeApp(firebaseOptions());
  clients = {
    app,
    auth: getAuth(app),
    db: getFirestore(app, FIRESTORE_DATABASE_ID),
    functions: getFunctions(app, FUNCTIONS_REGION),
  };
  return clients;
}

/** Typed callable. Errors keep the Firebase `code` (e.g. functions/permission-denied). */
export async function call<Req, Res>(name: string, data: Req): Promise<Res> {
  const fn = httpsCallable<Req, Res>(firebase().functions, name);
  return (await fn(data)).data;
}

/** A user-facing message for a callable error. */
export function errorMessage(err: unknown, fallback = 'Something went wrong. Please try again.'): string {
  if (typeof err === 'object' && err !== null && 'message' in err) {
    const { code, message } = err as { code?: string; message?: string };
    if (code === 'functions/unavailable' || code === 'unavailable') return 'Could not reach ChitChat. Check your connection.';
    if (code === 'functions/internal' || !message) return fallback;
    return message;
  }
  return fallback;
}

const photoUrls = new Map<string, Promise<string | null>>();

/** Download URL for a Storage path such as avatars/<uid>/<file> (null if not readable). */
export function storageUrl(path: string | null | undefined): Promise<string | null> {
  if (!path) return Promise.resolve(null);
  let hit = photoUrls.get(path);
  if (!hit) {
    hit = getDownloadURL(ref(getStorage(firebase().app), path)).catch(() => null);
    photoUrls.set(path, hit);
  }
  return hit;
}
