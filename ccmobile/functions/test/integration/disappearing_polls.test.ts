// Per-chat disappearing timer, expiresAt cleanup, poll tallies (anonymous and
// ranked), poll reminders and scheduled polls, against the emulators. The
// scheduled functions are called directly with a chosen "now": the emulator
// does not run Cloud Scheduler.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { collection, doc, getDoc, getDocs, serverTimestamp, setDoc, Timestamp } from 'firebase/firestore';
import { Timestamp as AdminTimestamp } from 'firebase-admin/firestore';
import { clearEmulators, signedInUser, waitFor, type TestClient } from './helpers';

let alice: TestClient;
let bob: TestClient;
let carol: TestClient;
let groupId: string;
let directId: string;

const base = { deliveredTo: {}, readBy: {}, reactions: {} };
const text = (c: TestClient, t = 'hi') => ({ senderId: c.uid, type: 'text', text: t, createdAt: serverTimestamp(), ...base });
const options = [{ id: 'o0', text: 'Pizza' }, { id: 'o1', text: 'Sushi' }, { id: 'o2', text: 'Tacos' }];
const admin = async () => (await import('../../src/config/firebase_admin')).db;

beforeAll(async () => {
  await clearEmulators();
  alice = await signedInUser('+27820000001', 'Alice');
  bob = await signedInUser('+27820000002', 'Bob');
  carol = await signedInUser('+27820000003', 'Carol');
  ({ chatId: directId } = await alice.call<{ chatId: string }>('createDirectChat', { otherUid: bob.uid }));
  await alice.call('createDirectChat', { otherUid: carol.uid });
  ({ chatId: groupId } = await alice.call<{ chatId: string }>('createGroup', { name: 'Lunch', members: [bob.uid, carol.uid] }));
}, 90_000);
afterAll(async () => {
  await Promise.all([alice?.close(), bob?.close(), carol?.close()]);
});

describe('disappearing timer', () => {
  it('any member sets it in a direct chat, with a system message; outsiders and odd values are refused', async () => {
    await bob.call('setDisappearingTimer', { chatId: directId, seconds: 3600 });
    expect((await getDoc(doc(alice.db, `chats/${directId}`))).get('disappearAfterSec')).toBe(3600);
    const notes = await getDocs(collection(alice.db, `chats/${directId}/messages`));
    expect(notes.docs.map((d) => d.get('text'))).toContain('Bob turned on disappearing messages: 1 hour');
    await expect(carol.call('setDisappearingTimer', { chatId: directId, seconds: 3600 })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(alice.call('setDisappearingTimer', { chatId: directId, seconds: 120 })).rejects.toMatchObject({ code: 'functions/invalid-argument' });
    await alice.call('setDisappearingTimer', { chatId: directId, seconds: 0 });
    expect((await getDoc(doc(alice.db, `chats/${directId}`))).get('disappearAfterSec')).toBe(0);
  });

  it('in a group only admins set it', async () => {
    await expect(bob.call('setDisappearingTimer', { chatId: groupId, seconds: 86400 })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    const r = await alice.call<{ changed: boolean }>('setDisappearingTimer', { chatId: groupId, seconds: 86400 });
    expect(r.changed).toBe(true);
    expect((await alice.call<{ changed: boolean }>('setDisappearingTimer', { chatId: groupId, seconds: 86400 })).changed).toBe(false);
    const notes = await getDocs(collection(bob.db, `chats/${groupId}/messages`));
    expect(notes.docs.map((d) => d.get('text'))).toContain('Alice turned on disappearing messages: 24 hours');
  });

  it('stamps expiresAt on new messages (createdAt + timer) on the server', async () => {
    const ref = doc(collection(bob.db, `chats/${groupId}/messages`));
    await setDoc(ref, text(bob, 'this will vanish'));
    const snap = await waitFor(async () => {
      const s = await getDoc(ref);
      return s.get('expiresAt') ? s : null;
    });
    const created = (snap.get('createdAt') as Timestamp).toMillis();
    expect((snap.get('expiresAt') as Timestamp).toMillis()).toBe(created + 86_400_000);
  });

  it('a chat with the timer off gets no expiresAt', async () => {
    const ref = doc(collection(alice.db, `chats/${directId}/messages`));
    await setDoc(ref, text(alice, 'stays'));
    await waitFor(async () => (await getDoc(doc(bob.db, `users/${bob.uid}/inbox/${directId}`))).get('lastMessage.id') === ref.id);
    expect((await getDoc(ref)).get('expiresAt')).toBeUndefined();
  });

  it('cleanup deletes messages whose expiresAt has passed (with votes), keeps the rest', async () => {
    const { deleteExpiredMessages } = await import('../../src/messages/disappearing');
    const db = await admin();
    const gone = doc(collection(alice.db, `chats/${groupId}/messages`));
    const kept = doc(collection(alice.db, `chats/${groupId}/messages`));
    await setDoc(gone, text(alice, 'old'));
    await setDoc(kept, text(alice, 'new'));
    await waitFor(async () => (await getDoc(gone)).get('expiresAt'));
    await waitFor(async () => (await getDoc(kept)).get('expiresAt'));
    await db.doc(`chats/${groupId}/messages/${gone.id}`).update({ expiresAt: AdminTimestamp.fromMillis(Date.now() - 1000) });
    await db.doc(`chats/${groupId}/messages/${gone.id}/votes/${bob.uid}`).set({ optionIds: ['o0'] });
    const n = await deleteExpiredMessages(undefined, 3);
    expect(n).toBeGreaterThanOrEqual(1);
    expect((await getDoc(gone)).exists()).toBe(false);
    expect((await db.collection(`chats/${groupId}/messages/${gone.id}/votes`).get()).empty).toBe(true);
    expect((await getDoc(kept)).exists()).toBe(true);
  });

  it('new chats start with the default timer from Settings > Privacy', async () => {
    await setDoc(doc(alice.db, `users/${alice.uid}/private/settings`), { privacy: { defaultDisappearSec: 3600 } }, { merge: true });
    const { chatId } = await alice.call<{ chatId: string }>('createGroup', { name: 'Timed', members: [bob.uid] });
    expect((await getDoc(doc(alice.db, `chats/${chatId}`))).get('disappearAfterSec')).toBe(3600);
    const notes = await getDocs(collection(alice.db, `chats/${chatId}/messages`));
    expect(notes.docs.map((d) => d.get('text'))).toContain('Alice turned on disappearing messages: 1 hour');
    await setDoc(doc(alice.db, `users/${alice.uid}/private/settings`), { privacy: { defaultDisappearSec: 0 } }, { merge: true });
  });
});

describe('polls', () => {
  const poll = (extra: Record<string, unknown> = {}) => ({
    senderId: alice.uid, type: 'poll', text: 'Lunch?', createdAt: serverTimestamp(), ...base,
    poll: { question: 'Lunch?', multiple: false, options, ...extra },
  });
  const vote = (c: TestClient, id: string, optionIds: string[]) =>
    setDoc(doc(c.db, `chats/${groupId}/messages/${id}/votes/${c.uid}`), { optionIds, votedAt: serverTimestamp() });

  it('anonymous poll: counts come from the server tally, other votes stay unreadable', async () => {
    const ref = doc(collection(alice.db, `chats/${groupId}/messages`));
    await setDoc(ref, poll({ anonymous: true }));
    await vote(bob, ref.id, ['o1']);
    await vote(carol, ref.id, ['o1']);
    await vote(alice, ref.id, ['o0']);
    const snap = await waitFor(async () => {
      const s = await getDoc(ref);
      return s.get('pollTally.voters') === 3 ? s : null;
    });
    expect(snap.get('pollTally.counts')).toEqual({ o0: 1, o1: 2, o2: 0 });
    expect(snap.get('pollTally.winners')).toEqual(['o1']);
    await expect(getDoc(doc(bob.db, `chats/${groupId}/messages/${ref.id}/votes/carol-not-me`))).rejects.toBeTruthy();
    await expect(getDoc(doc(bob.db, `chats/${groupId}/messages/${ref.id}/votes/${carol.uid}`))).rejects.toBeTruthy();
    await expect(getDocs(collection(bob.db, `chats/${groupId}/messages/${ref.id}/votes`))).rejects.toBeTruthy();
    expect((await getDoc(doc(bob.db, `chats/${groupId}/messages/${ref.id}/votes/${bob.uid}`))).get('optionIds')).toEqual(['o1']);
  }, 60_000);

  it('ranked poll: instant runoff decides, and changing a vote recounts', async () => {
    const ref = doc(collection(alice.db, `chats/${groupId}/messages`));
    await setDoc(ref, poll({ ranked: true }));
    await vote(alice, ref.id, ['o0', 'o1']);
    await vote(bob, ref.id, ['o2', 'o1']);
    await vote(carol, ref.id, ['o0', 'o2']);
    const first = await waitFor(async () => {
      const s = await getDoc(ref);
      return s.get('pollTally.voters') === 3 ? s : null;
    });
    expect(first.get('pollTally.winners')).toEqual(['o0']);
    expect(first.get('pollTally.borda')).toBeTruthy();
    await vote(carol, ref.id, ['o2', 'o1']);
    const second = await waitFor(async () => {
      const s = await getDoc(ref);
      return (s.get('pollTally.counts') as Record<string, number> | undefined)?.o2 === 2 ? s : null;
    });
    expect(second.get('pollTally.winners')).toEqual(['o2']);
  }, 60_000);

  it('the creator reminds people who have not voted; others cannot; not twice in a row', async () => {
    const ref = doc(collection(alice.db, `chats/${groupId}/messages`));
    await setDoc(ref, poll({ closesAt: Timestamp.fromMillis(Date.now() + 5 * 3600_000) }));
    await vote(bob, ref.id, ['o0']);
    await expect(bob.call('remindPollVoters', { chatId: groupId, messageId: ref.id })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    const r = await alice.call<{ reminded: number }>('remindPollVoters', { chatId: groupId, messageId: ref.id });
    expect(r.reminded).toBe(1); // Carol; Bob voted, Alice made it
    await expect(alice.call('remindPollVoters', { chatId: groupId, messageId: ref.id })).rejects.toMatchObject({ code: 'functions/resource-exhausted' });
    // The server stamped an automatic reminder an hour before closing.
    const stamped = await waitFor(async () => (await getDoc(ref)).get('pollRemindAt'));
    expect((stamped as Timestamp).toMillis()).toBe(((await getDoc(ref)).get('poll.closesAt') as Timestamp).toMillis() - 3600_000);
  }, 60_000);

  it('refuses reminders for a closed poll', async () => {
    const db = await admin();
    const id = 'closedpoll';
    await db.doc(`chats/${groupId}/messages/${id}`).set({
      senderId: alice.uid, type: 'poll', createdAt: AdminTimestamp.now(), ...base,
      poll: { question: 'Old?', options, closesAt: AdminTimestamp.fromMillis(Date.now() - 1000) },
    });
    await expect(alice.call('remindPollVoters', { chatId: groupId, messageId: id })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
  });

  it('the automatic reminder goes to non-voters of polls closing soon, once', async () => {
    const { sendDueAutoReminders } = await import('../../src/messages/polls.service');
    const db = await admin();
    const id = 'autoremind';
    const ref = db.doc(`chats/${groupId}/messages/${id}`);
    await ref.set({
      senderId: alice.uid, type: 'poll', createdAt: AdminTimestamp.now(), ...base,
      poll: { question: 'Soon?', options, closesAt: AdminTimestamp.fromMillis(Date.now() + 30 * 60_000) },
      pollRemindAt: AdminTimestamp.fromMillis(Date.now() - 1000),
    });
    await ref.collection('votes').doc(bob.uid).set({ optionIds: ['o0'] });
    expect(await sendDueAutoReminders()).toBe(1); // Carol
    expect((await ref.get()).get('pollRemindAt')).toBeUndefined();
    expect(await sendDueAutoReminders()).toBe(0);
  });

  it('scheduled polls: the sender lists and cancels; due ones are posted once, others dropped', async () => {
    const { publishDueScheduledPolls } = await import('../../src/messages/polls.service');
    const db = await admin();
    const sched = (c: TestClient, id: string) => doc(c.db, `chats/${groupId}/scheduled/${id}`);
    const body = (c: TestClient) => ({
      senderId: c.uid, type: 'poll', sendAt: Timestamp.fromMillis(Date.now() + 120_000), createdAt: serverTimestamp(),
      poll: { question: 'Friday?', multiple: false, options },
    });
    await setDoc(sched(alice, 'sp1'), body(alice));
    await setDoc(sched(bob, 'sp2'), body(bob));
    await setDoc(sched(carol, 'sp3'), body(carol));
    // Carol left before it was due.
    await db.doc(`chats/${groupId}`).update({ members: [alice.uid, bob.uid] });
    // Cancelled by its sender.
    await (await import('firebase/firestore')).deleteDoc(sched(bob, 'sp2'));
    const later = AdminTimestamp.fromMillis(Date.now() + 5 * 60_000);
    const first = await publishDueScheduledPolls(later);
    expect(first).toEqual({ posted: 1, dropped: 1 });
    const posted = await getDoc(doc(alice.db, `chats/${groupId}/messages/sp1`));
    expect(posted.get('type')).toBe('poll');
    expect(posted.get('senderId')).toBe(alice.uid);
    expect(posted.get('poll.question')).toBe('Friday?');
    expect((await getDoc(doc(bob.db, `chats/${groupId}/messages/sp2`))).exists()).toBe(false);
    expect((await getDoc(doc(bob.db, `chats/${groupId}/messages/sp3`))).exists()).toBe(false);
    expect(await publishDueScheduledPolls(later)).toEqual({ posted: 0, dropped: 0 });
  }, 60_000);
});
