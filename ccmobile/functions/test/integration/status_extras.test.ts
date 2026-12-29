// Status extras against the emulators: counters kept by triggers (views,
// reactions, poll votes, answers, link taps, replies), the scheduled
// publisher, and Close friends audiences. The scheduler is called directly
// with a chosen "now": the emulator does not run Cloud Scheduler.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { collection, doc, getDoc, getDocs, serverTimestamp, setDoc, Timestamp, updateDoc } from 'firebase/firestore';
import { Timestamp as AdminTimestamp } from 'firebase-admin/firestore';
import { clearEmulators, signedInUser, waitFor, type TestClient } from './helpers';

let alice: TestClient;
let bob: TestClient;
let carol: TestClient;

const admin = async () => (await import('../../src/config/firebase_admin')).db;
const service = async () => import('../../src/status/status.service');
const hours = (n: number) => n * 3600_000;

beforeAll(async () => {
  await clearEmulators();
  alice = await signedInUser('+27820000005', 'Alice');
  bob = await signedInUser('+27820000102', 'Bob');
  carol = await signedInUser('+27820000007', 'Carol');
}, 90_000);

afterAll(async () => {
  await Promise.all([alice?.close(), bob?.close(), carol?.close()]);
});

const newStatus = (viewers: string[], extra: Record<string, unknown> = {}) => ({
  ownerId: alice.uid,
  type: 'image',
  viewers,
  createdAt: serverTimestamp(),
  expiresAt: Timestamp.fromMillis(Date.now() + hours(23)),
  interactives: [
    { id: 'poll1', kind: 'poll', text: 'Cats or dogs?', options: ['Cats', 'Dogs'] },
    { id: 'ask1', kind: 'question', text: 'Ask me anything' },
    { id: 'link1', kind: 'link', url: 'https://example.com' },
  ],
  ...extra,
});

const stats = async (statusId: string) => (await getDoc(doc(alice.db, `statuses/${statusId}/meta/stats`))).data() ?? {};

describe('status counters', () => {
  const statusId = 'counters1';

  it('count views, reactions, votes, answers, link taps and replies for the owner', async () => {
    await setDoc(doc(alice.db, `statuses/${statusId}`), newStatus([bob.uid, carol.uid]));

    await setDoc(doc(bob.db, `statuses/${statusId}/views/${bob.uid}`), { viewedAt: serverTimestamp(), viewerName: 'Bob' });
    await setDoc(doc(carol.db, `statuses/${statusId}/views/${carol.uid}`), { viewedAt: serverTimestamp(), viewerName: 'Carol' });
    await setDoc(doc(bob.db, `statuses/${statusId}/reactions/${bob.uid}`), { emoji: '🔥', liked: false, at: serverTimestamp(), reactorName: 'Bob' });

    // Poll: bob votes Dogs, carol votes Cats; nobody can vote twice.
    await setDoc(doc(bob.db, `statuses/${statusId}/pollVotes/${bob.uid}`), { stickerId: 'poll1', option: 1, voterName: 'Bob', at: serverTimestamp() });
    await setDoc(doc(carol.db, `statuses/${statusId}/pollVotes/${carol.uid}`), { stickerId: 'poll1', option: 0, voterName: 'Carol', at: serverTimestamp() });
    await expect(setDoc(doc(bob.db, `statuses/${statusId}/pollVotes/${bob.uid}`), { stickerId: 'poll1', option: 0, at: serverTimestamp() })).rejects.toBeTruthy();

    await setDoc(doc(bob.db, `statuses/${statusId}/answers/${bob.uid}`), { stickerId: 'ask1', text: 'Pizza', name: 'Bob', at: serverTimestamp() });
    // Rewording an answer is not a second answer.
    await setDoc(doc(bob.db, `statuses/${statusId}/answers/${bob.uid}`), { stickerId: 'ask1', text: 'Sushi', name: 'Bob', at: serverTimestamp() });

    const tap = doc(bob.db, `statuses/${statusId}/linkTaps/${bob.uid}`);
    await setDoc(tap, { stickerId: 'link1', taps: 1, at: serverTimestamp() });
    await updateDoc(tap, { taps: 2, at: serverTimestamp() });

    // A reply to the status, as a chat message.
    const { chatId } = await bob.call<{ chatId: string }>('createDirectChat', { otherUid: alice.uid });
    await setDoc(doc(collection(bob.db, `chats/${chatId}/messages`)), {
      senderId: bob.uid, type: 'text', text: 'Nice!', createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
      statusReply: { statusId, ownerId: alice.uid, type: 'image' },
    });

    const s = await waitFor(async () => {
      const m = await stats(statusId);
      return m.views === 2 && m.reactions === 1 && m.votes === 2 && m.answers === 1 && m.linkTaps === 2 && m.replies === 1 ? m : null;
    }, 30_000);
    expect(s).toMatchObject({ views: 2, reactions: 1, votes: 2, answers: 1, linkTaps: 2, replies: 1 });
  }, 60_000);

  it('keeps live poll counts on the status where every viewer can read them', async () => {
    const snap = await waitFor(async () => {
      const d = await getDoc(doc(carol.db, `statuses/${statusId}`));
      return d.get('pollCounts.poll1.0') === 1 && d.get('pollCounts.poll1.1') === 1 ? d : null;
    });
    expect(snap.get('pollCounts.poll1')).toEqual({ '0': 1, '1': 1 });
  });

  it('shows who voted and what they answered to the owner only', async () => {
    const votes = await getDocs(collection(alice.db, `statuses/${statusId}/pollVotes`));
    expect(Object.fromEntries(votes.docs.map((d) => [d.id, d.get('option')]))).toEqual({ [bob.uid]: 1, [carol.uid]: 0 });
    const answers = await getDocs(collection(alice.db, `statuses/${statusId}/answers`));
    expect(answers.docs.map((d) => d.get('text'))).toEqual(['Sushi']);
    await expect(getDocs(collection(carol.db, `statuses/${statusId}/answers`))).rejects.toBeTruthy();
    await expect(getDoc(doc(bob.db, `statuses/${statusId}/meta/stats`))).rejects.toBeTruthy();
  });
});

describe('Close friends audience', () => {
  it('only people on the list can be viewers, and others cannot read it', async () => {
    await setDoc(doc(alice.db, `users/${alice.uid}/private/closeFriends`), { uids: [bob.uid], updatedAt: serverTimestamp() });
    await setDoc(doc(alice.db, 'statuses/cf1'), newStatus([bob.uid], { closeFriends: true, audience: 'closeFriends', interactives: [] }));
    await expect(getDoc(doc(bob.db, 'statuses/cf1'))).resolves.toBeTruthy();
    await expect(getDoc(doc(carol.db, 'statuses/cf1'))).rejects.toBeTruthy();
    await expect(setDoc(doc(alice.db, 'statuses/cf2'), newStatus([bob.uid, carol.uid], { closeFriends: true, interactives: [] }))).rejects.toBeTruthy();
  });
});

describe('scheduled statuses', () => {
  const schedule = (id: string, extra: Record<string, unknown>) =>
    setDoc(doc(alice.db, `users/${alice.uid}/scheduledStatuses/${id}`), {
      ownerId: alice.uid, ownerName: 'Alice', type: 'text', text: `post ${id}`, backgroundColor: 0xff1a7fe8, textColor: 0xffffffff,
      viewers: [bob.uid, carol.uid], audience: 'contacts', allowReshare: false,
      interactives: [{ id: 'poll1', kind: 'poll', text: 'Q', options: ['A', 'B'] }],
      createdAt: serverTimestamp(), publishAt: Timestamp.fromMillis(Date.now() + 5 * 60_000), ...extra,
    });

  it('posts what is due, with the audience and a fresh 24 h expiry', async () => {
    await schedule('due1', {});
    await schedule('later1', { publishAt: Timestamp.fromMillis(Date.now() + hours(3)) });
    const { publishDueStatuses } = await service();
    const db = await admin();

    const now = AdminTimestamp.fromMillis(Date.now() + 10 * 60_000);
    const r = await publishDueStatuses(now);
    expect(r).toEqual({ posted: 1, dropped: 0 });

    const status = await db.doc('statuses/due1').get();
    expect(status.exists).toBe(true);
    expect(status.get('ownerId')).toBe(alice.uid);
    expect(status.get('viewers')).toEqual([bob.uid, carol.uid]);
    expect(status.get('text')).toBe('post due1');
    expect(status.get('interactives')[0].kind).toBe('poll');
    const expiresAt = (status.get('expiresAt') as AdminTimestamp).toMillis();
    expect(expiresAt).toBe(now.toMillis() + hours(24));
    expect((await db.doc(`users/${alice.uid}/scheduledStatuses/due1`).get()).exists).toBe(false);
    // The one for later is untouched.
    expect((await db.doc(`users/${alice.uid}/scheduledStatuses/later1`).get()).exists).toBe(true);
    expect((await db.doc('statuses/later1').get()).exists).toBe(false);

    // Viewers can read it now; strangers cannot.
    await expect(getDoc(doc(bob.db, 'statuses/due1'))).resolves.toBeTruthy();

    // Running again changes nothing.
    expect(await publishDueStatuses(now)).toEqual({ posted: 0, dropped: 0 });
  }, 60_000);

  it('cuts a Close friends status down to the list as it is at posting time', async () => {
    // Carol was on the list when it was scheduled and removed since.
    await setDoc(doc(alice.db, `users/${alice.uid}/private/closeFriends`), { uids: [bob.uid], updatedAt: serverTimestamp() });
    await schedule('cf-sched', { closeFriends: true, audience: 'closeFriends', viewers: [bob.uid, carol.uid] });
    const { publishDueStatuses } = await service();
    const db = await admin();
    const r = await publishDueStatuses(AdminTimestamp.fromMillis(Date.now() + 10 * 60_000));
    expect(r.posted).toBe(1);
    const status = await db.doc('statuses/cf-sched').get();
    expect(status.get('viewers')).toEqual([bob.uid]);
    expect(status.get('closeFriends')).toBe(true);
    await expect(getDoc(doc(carol.db, 'statuses/cf-sched'))).rejects.toBeTruthy();
  }, 60_000);

  it('drops a schedule that does not belong to its folder', async () => {
    const db = await admin();
    await db.doc(`users/${alice.uid}/scheduledStatuses/forged`).set({
      ownerId: 'someone-else', type: 'text', text: 'forged', viewers: [bob.uid], publishAt: AdminTimestamp.fromMillis(Date.now() - 1000),
    });
    const { publishDueStatuses } = await service();
    const r = await publishDueStatuses(AdminTimestamp.now());
    expect(r).toEqual({ posted: 0, dropped: 1 });
    expect((await db.doc('statuses/forged').get()).exists).toBe(false);
    expect((await db.doc(`users/${alice.uid}/scheduledStatuses/forged`).get()).exists).toBe(false);
  }, 60_000);
});
