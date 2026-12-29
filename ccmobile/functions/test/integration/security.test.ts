// Who can message me, two-step PIN, sign-in alerts, scam detection.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { doc, getDoc, getDocs, collection, serverTimestamp, setDoc, updateDoc } from 'firebase/firestore';
import { initializeApp as adminApp, getApps } from 'firebase-admin/app';
import { getFirestore as adminFirestore } from 'firebase-admin/firestore';
import { client, clearEmulators, signedInUser, waitFor, DATABASE_ID, PROJECT_ID, type TestClient } from './helpers';

let alice: TestClient;
let bob: TestClient;
let carol: TestClient;
let spammer: TestClient;
const admin = () => {
  if (!getApps().length) adminApp({ projectId: PROJECT_ID });
  return adminFirestore(DATABASE_ID);
};

beforeAll(async () => {
  await clearEmulators();
  alice = await signedInUser('+27820000001', 'Alice');
  bob = await signedInUser('+27820000002', 'Bob');
  carol = await signedInUser('+27820000003', 'Carol');
  spammer = await signedInUser('+27820000004', 'Spammer');
});
afterAll(async () => {
  await Promise.all([alice?.close(), bob?.close(), carol?.close(), spammer?.close()]);
});

const setMessagesPrivacy = (u: TestClient, level: 'Everyone' | 'Contacts' | 'Nobody') =>
  updateDoc(doc(u.db, 'users', u.uid), {
    privacyPublic: { lastSeen: 'Contacts', profilePhoto: 'Contacts', about: 'Everyone', groups: 'Contacts', calls: 'Everyone', messages: level, readReceipts: true },
    updatedAt: serverTimestamp(),
  });

describe('who can message me', () => {
  it('Contacts: refuses a stranger, accepts once their number is in my phone book', async () => {
    await setMessagesPrivacy(carol, 'Contacts');
    await expect(alice.call('createDirectChat', { otherUid: carol.uid })).rejects.toMatchObject({
      code: 'functions/permission-denied',
      details: { code: 'MESSAGES_CONTACTS_ONLY' },
    });
    // Carol's phone book has Alice's number (matchContacts is how the app syncs it).
    await carol.call('matchContacts', { phones: [alice.phone] });
    const { chatId } = await alice.call<{ chatId: string }>('createDirectChat', { otherUid: carol.uid });
    expect(chatId).toMatch(/^d_/);
  });
  it('Nobody: refuses a new chat, but an existing chat keeps working', async () => {
    const { chatId } = await alice.call<{ chatId: string }>('createDirectChat', { otherUid: bob.uid });
    await setMessagesPrivacy(bob, 'Nobody');
    await expect(carol.call('createDirectChat', { otherUid: bob.uid })).rejects.toMatchObject({ details: { code: 'MESSAGES_NOBODY' } });
    expect((await alice.call<{ chatId: string }>('createDirectChat', { otherUid: bob.uid })).chatId).toBe(chatId);
    await setDoc(doc(alice.db, `chats/${chatId}/messages/ok1`), {
      senderId: alice.uid, type: 'text', text: 'Still can write', createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
    });
  });
  it('people who share a chat count as contacts', async () => {
    await setMessagesPrivacy(alice, 'Contacts');
    // Bob chatted with Alice before, so he may open it again; Carol did too.
    expect((await bob.call<{ chatId: string }>('createDirectChat', { otherUid: alice.uid })).chatId).toMatch(/^d_/);
    await expect(spammer.call('createDirectChat', { otherUid: alice.uid })).rejects.toMatchObject({ details: { code: 'MESSAGES_CONTACTS_ONLY' } });
  });
});

describe('two-step verification', () => {
  const signIn = async (phone: string) => {
    // OTP requests have a resend cooldown; the test does not wait for it.
    const stale = await admin().collection('rateLimits').get();
    await Promise.all(stale.docs.map((d) => d.ref.delete()));
    const c = client();
    const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone, app: 'messenger' });
    return { c, res: await c.call<any>('verifyOtp', { challengeId, code: '123456' }) };
  };
  it('requires the PIN after the OTP, locks after repeated wrong PINs, then lets the right PIN in', async () => {
    await expect(bob.call('setTwoStepPin', { pin: '12345' })).rejects.toMatchObject({ code: 'functions/invalid-argument' });
    await bob.call('setTwoStepPin', { pin: '482915', recoveryEmail: 'bob@example.com' });
    // Nothing secret is readable from the app.
    await expect(getDoc(doc(bob.db, `twoStepPins/${bob.uid}`))).rejects.toBeTruthy();
    const state = await getDoc(doc(bob.db, `users/${bob.uid}/security/state`));
    expect(state.get('twoStepEnabled')).toBe(true);
    expect(state.get('recoveryEmail')).toBe('b***@example.com');
    expect(state.get('recoveryEmailVerified')).toBe(false);
    await expect(setDoc(doc(bob.db, `users/${bob.uid}/security/state`), { twoStepEnabled: false })).rejects.toBeTruthy();

    // New phone: OTP ok, but no token yet.
    const { c, res } = await signIn('+27820000002');
    expect(res.pinRequired).toBe(true);
    expect(res.customToken).toBeNull();
    expect(typeof res.pinTicket).toBe('string');
    await expect(c.call('verifyTwoStepPin', { ticket: res.pinTicket, pin: '000000' })).rejects.toMatchObject({ details: { code: 'PIN_WRONG' } });
    for (let i = 0; i < 3; i++) await c.call('verifyTwoStepPin', { ticket: res.pinTicket, pin: '000000' }).catch(() => undefined);
    // 5th wrong try locks the PIN (also for a fresh ticket).
    await expect(c.call('verifyTwoStepPin', { ticket: res.pinTicket, pin: '000000' })).rejects.toMatchObject({ details: { code: 'PIN_LOCKED' } });
    const second = (await signIn('+27820000002')).res;
    await expect(c.call('verifyTwoStepPin', { ticket: second.pinTicket, pin: '482915' })).rejects.toMatchObject({ details: { code: 'PIN_LOCKED' } });
    const log = await getDocs(collection(bob.db, `users/${bob.uid}/securityEvents`));
    expect(log.docs.some((d) => d.get('type') === 'pinLocked')).toBe(true);

    // Lock expires (admin moves the clock for the test): the right PIN works.
    await admin().doc(`twoStepPins/${bob.uid}`).update({ lockedUntil: null });
    const ok = await c.call<any>('verifyTwoStepPin', { ticket: second.pinTicket, pin: '482915' });
    expect(ok.customToken.split('.')).toHaveLength(3);
    // The ticket is single use.
    await expect(c.call('verifyTwoStepPin', { ticket: second.pinTicket, pin: '482915' })).rejects.toBeTruthy();
  }, 60_000);
  it('changing or turning off the PIN needs the current one; off means plain OTP again', async () => {
    await expect(bob.call('setTwoStepPin', { pin: '111111' })).rejects.toMatchObject({ code: 'functions/invalid-argument' });
    await bob.call('setTwoStepPin', { pin: '111111', currentPin: '482915' });
    await expect(bob.call('disableTwoStepPin', { pin: '482915' })).rejects.toMatchObject({ details: { code: 'PIN_WRONG' } });
    await bob.call('disableTwoStepPin', { pin: '111111' });
    const { res } = await (async () => {
      const stale = await admin().collection('rateLimits').get();
      await Promise.all(stale.docs.map((d) => d.ref.delete()));
      const c = client();
      const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone: '+27820000002', app: 'messenger' });
      return { res: await c.call<any>('verifyOtp', { challengeId, code: '123456' }) };
    })();
    expect(res.pinRequired).toBe(false);
    expect(res.customToken.split('.')).toHaveLength(3);
  }, 60_000);
});

describe('forgotten PIN', () => {
  it('a signed-in phone can ask for a reset; the PIN is cleared once the 7 days are over', async () => {
    await carol.call('setTwoStepPin', { pin: '246810' });
    const asked = await carol.call<{ resetAt: number }>('requestPinReset');
    expect(asked.resetAt).toBeGreaterThan(Date.now() + 6 * 864e5);
    expect((await getDoc(doc(carol.db, `users/${carol.uid}/security/state`))).get('twoStepEnabled')).toBe(true);
    // Time passes (admin edits the date): the next sign-in no longer asks for the PIN.
    await admin().doc(`twoStepPins/${carol.uid}`).update({ resetAt: new Date(Date.now() - 1000) });
    const stale = await admin().collection('rateLimits').get();
    await Promise.all(stale.docs.map((d) => d.ref.delete()));
    const c = client();
    const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone: '+27820000003', app: 'messenger' });
    const res = await c.call<any>('verifyOtp', { challengeId, code: '123456' });
    expect(res.pinRequired).toBe(false);
    expect((await getDoc(doc(carol.db, `users/${carol.uid}/security/state`))).get('twoStepEnabled')).toBe(false);
  }, 60_000);
});

describe('security activity and Secure my account', () => {
  it('logs a new device sign-in as an alert when another device exists, and secures the account', async () => {
    await setDoc(doc(carol.db, `users/${carol.uid}/devices/phone-1`), { platform: 'ios', app: 'messenger', model: 'iPhone 14', updatedAt: serverTimestamp() });
    await setDoc(doc(carol.db, `users/${carol.uid}/devices/phone-2`), { platform: 'ios', app: 'messenger', model: 'iPhone 15', updatedAt: serverTimestamp() });
    const events = await waitFor(async () => {
      const s = await getDocs(collection(carol.db, `users/${carol.uid}/securityEvents`));
      const alert = s.docs.find((d) => d.get('alert') === true && d.get('deviceName') === 'iPhone 15');
      return alert ? s : null;
    });
    const alert = events.docs.find((d) => d.get('alert') === true && d.get('deviceName') === 'iPhone 15')!;
    expect(alert.get('type')).toBe('newSignIn');
    expect(alert.get('title')).toContain('iPhone 15');
    // Events are server-written.
    await expect(setDoc(doc(carol.db, `users/${carol.uid}/securityEvents/x`), { type: 'x' })).rejects.toBeTruthy();

    const res = await carol.call<{ customToken: string; signedOut: number }>('secureMyAccount', { keepDeviceId: 'phone-2' });
    expect(res.customToken.split('.')).toHaveLength(3);
    expect((await getDoc(doc(carol.db, `users/${carol.uid}/devices/phone-1`))).get('forceLogout')).toBe(true);
    expect((await getDoc(doc(carol.db, `users/${carol.uid}/devices/phone-2`))).get('forceLogout')).not.toBe(true);
    expect((await getDoc(doc(carol.db, `users/${carol.uid}/securityEvents/${alert.id}`))).get('resolved')).toBe(true);
  }, 60_000);
});

describe('device names', () => {
  it('renames and hides a linked device', async () => {
    await admin().doc(`users/${alice.uid}/linkedDevices/tab`).set({ name: 'iPad', isCompanion: true, type: 'tablet', platform: 'ios', os: '' });
    await alice.call('updateLinkedDevice', { deviceId: 'tab', name: 'Kitchen iPad', hidden: true });
    const row = await getDoc(doc(alice.db, `users/${alice.uid}/linkedDevices/tab`));
    expect(row.get('customName')).toBe('Kitchen iPad');
    expect(row.get('hidden')).toBe(true);
    await expect(alice.call('updateLinkedDevice', { deviceId: 'tab' })).rejects.toMatchObject({ code: 'functions/invalid-argument' });
  });
});

describe('repeated scam messages', () => {
  it('flags a sender who sends the same text to more than 20 chats and marks the messages', async () => {
    const text = 'Congratulations you won R5000 send your account number and OTP to claim';
    const victims: TestClient[] = [];
    const chatIds: string[] = [];
    // 21 other people (admin-made accounts keep it quick).
    const db = admin();
    for (let i = 0; i < 21; i++) {
      const uid = `victim${i}`;
      await db.doc(`users/${uid}`).set({ displayName: `V${i}`, phoneNumber: `+2783000${String(i).padStart(4, '0')}` });
      const { chatId } = await spammer.call<{ chatId: string }>('createDirectChat', { otherUid: uid });
      chatIds.push(chatId);
    }
    expect(victims).toHaveLength(0);
    for (let i = 0; i < chatIds.length; i++) {
      await setDoc(doc(spammer.db, `chats/${chatIds[i]}/messages/s${i}`), {
        senderId: spammer.uid, type: 'text', text, createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
      });
    }
    const flagged = await waitFor(async () => {
      const u = await db.doc(`users/${spammer.uid}`).get();
      return u.get('flags.massMessaging') === true ? u : null;
    }, 30_000);
    expect(flagged.get('flags.massMessaging')).toBe(true);
    await waitFor(async () => {
      const marks = await Promise.all(chatIds.map(async (c, i) => (await db.doc(`chats/${c}/messages/s${i}`).get()).get('suspected') === true));
      return marks.every(Boolean);
    }, 30_000);
  }, 120_000);
  it('a client cannot set suspected or flags itself', async () => {
    const { chatId } = await alice.call<{ chatId: string }>('createDirectChat', { otherUid: carol.uid });
    await expect(setDoc(doc(alice.db, `chats/${chatId}/messages/x1`), {
      senderId: alice.uid, type: 'text', text: 'hi', suspected: true, createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
    })).rejects.toBeTruthy();
    await expect(updateDoc(doc(alice.db, 'users', alice.uid), { flags: { massMessaging: false }, updatedAt: serverTimestamp() })).rejects.toBeTruthy();
    await expect(updateDoc(doc(alice.db, 'users', alice.uid), { verifiedBusiness: true, updatedAt: serverTimestamp() })).rejects.toBeTruthy();
  });
});
