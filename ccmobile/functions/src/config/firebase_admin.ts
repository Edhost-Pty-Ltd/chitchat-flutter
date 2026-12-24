import { getApps, initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
import { getDatabase } from 'firebase-admin/database';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { getStorage } from 'firebase-admin/storage';
import { FIRESTORE_DATABASE_ID, RTDB_URL, isEmulator } from './environment';

// Realtime Database (presence, typing) lives in europe-west1; RTDB has no
// African location. On the emulator the namespace follows the demo project.
const projectId = process.env.GCLOUD_PROJECT ?? 'demo-chitchat';
// Passing options to initializeApp() skips the automatic FIREBASE_CONFIG
// lookup, so the default Storage bucket must be given here or bucket() throws
// (media cleanup silently did nothing before this was set).
const runtimeConfig = JSON.parse(process.env.FIREBASE_CONFIG ?? '{}') as { storageBucket?: string };
if (getApps().length === 0) {
  initializeApp({
    databaseURL: isEmulator() ? `https://${projectId}-default-rtdb.firebaseio.com` : RTDB_URL,
    storageBucket: runtimeConfig.storageBucket || `${projectId}.firebasestorage.app`,
  });
}

/** The app's database: `chitchat-za` in africa-south1 (Johannesburg). */
export const db = getFirestore(FIRESTORE_DATABASE_ID);
db.settings({ ignoreUndefinedProperties: true });
export const auth = getAuth();
export const rtdb = () => getDatabase();
export const messaging = () => getMessaging();
export const bucket = () => getStorage().bucket();
