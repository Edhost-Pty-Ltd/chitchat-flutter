// iPhone delivery receipts from the notification extension (ackDelivery):
// the push carries a one-time code; only its hash is on the message.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { doc, getDoc, serverTimestamp, setDoc } from 'firebase/firestore';
import { createHash, randomBytes } from 'node:crypto';
import { initializeApp as adminApp, getApps } from 'firebase-admin/app';
import { getFirestore as adminFirestore } from 'firebase-admin/firestore';
import { clearEmulators, signedInUser, waitFor, DATABASE_ID, PROJECT_ID, REGION, type TestClient } from './helpers';

let sam: TestClient;
let iris: TestClient; // has an iPhone
const url = `http://127.0.0.1:5001/${PROJECT_ID}/${REGION}/ackDelivery`;
const sha256 = (v: string) => createHash('sha256').update(v).digest('hex');
const post = (body: unknown) =>
  fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });

beforeAll(async () => {
  await clearEmulators();
  sam = await signedInUser('+27820000101', 'Sam');
  iris = await signedInUser('+27820000102', 'Iris');
  await setDoc(doc(iris.db, `users/${iris.uid}/devices/iphone-1`), {
    platform: 'ios', app: 'messenger', apnsToken: 'aa'.repeat(32), updatedAt: serverTimestamp(),
  });
});

afterAll(async () => {
  await Promise.all([sam?.close(), iris?.close()]);
});

describe('delivery receipt from the iPhone notification extension', () => {
  it('marks delivered with the code from the push, once', async () => {
    const { chatId } = await sam.call<{ chatId: string }>('createDirectChat', { otherUid: iris.uid });
    await setDoc(doc(sam.db, `chats/${chatId}/messages/d1`), {
      senderId: sam.uid, type: 'text', text: 'Are you there?', createdAt: serverTimestamp(),
      deliveredTo: {}, readBy: {}, reactions: {},
    });
    // The server put a hash for Iris's iPhone on the message before pushing.
    const hashed = await waitFor(async () => {
      const s = await getDoc(doc(sam.db, `chats/${chatId}/messages/d1`));
      const h = s.get(`ackHash.${iris.uid}`);
      return typeof h === 'string' ? h : null;
    });
    expect(hashed).toMatch(/^[0-9a-f]{64}$/);
    expect((await getDoc(doc(sam.db, `chats/${chatId}/messages/d1`))).get(`deliveredTo.${iris.uid}`)).toBeUndefined();

    // The code only exists in the push; stand in a known one (admin).
    if (!getApps().length) adminApp({ projectId: PROJECT_ID });
    const code = randomBytes(24).toString('base64url');
    await adminFirestore(DATABASE_ID).doc(`chats/${chatId}/messages/d1`).update({ [`ackHash.${iris.uid}`]: sha256(code) });

    const wrong = randomBytes(24).toString('base64url');
    expect((await post({ chatId, messageId: 'd1', uid: iris.uid, code: wrong })).status).toBe(403);
    expect((await post({ chatId, messageId: 'd1', uid: sam.uid, code })).status).toBe(403);
    expect((await post({ chatId, messageId: 'd1', uid: iris.uid })).status).toBe(400);

    expect((await post({ chatId, messageId: 'd1', uid: iris.uid, code })).status).toBe(200);
    const after = await getDoc(doc(sam.db, `chats/${chatId}/messages/d1`));
    expect(after.get(`deliveredTo.${iris.uid}`)).toBeTruthy();
    expect(after.get(`ackHash.${iris.uid}`)).toBeUndefined();
    // One time only.
    expect((await post({ chatId, messageId: 'd1', uid: iris.uid, code })).status).toBe(403);

    // Sam's chat list shows it delivered (the second tick).
    const row = await waitFor(async () => {
      const s = await getDoc(doc(sam.db, `users/${sam.uid}/inbox/${chatId}`));
      return s.get('lastStatus.status') === 'delivered' ? s : null;
    });
    expect(row.get('lastStatus.id')).toBe('d1');
  });

  it('refuses anything but POST', async () => {
    expect((await fetch(url)).status).toBe(405);
  });
});
