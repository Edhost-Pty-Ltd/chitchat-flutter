import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterAll, beforeAll, beforeEach, describe, it } from 'vitest';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from '@firebase/rules-unit-testing';
import { Timestamp, deleteDoc, deleteField, doc, getDoc, serverTimestamp, setDoc, updateDoc, getDocs, collection, query, where } from 'firebase/firestore';

let env: RulesTestEnvironment;

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-chitchat-rules',
    firestore: { rules: readFileSync(resolve(__dirname, '../../../firestore.rules'), 'utf8'), host: '127.0.0.1', port: 8080 },
  });
});
afterAll(async () => env?.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    for (const [uid, type] of [['alice', 'personal'], ['bob', 'business'], ['eve', 'personal']] as const) {
      await setDoc(doc(db, 'users', uid), { uid, displayName: uid, accountType: type, privacyPublic: { profilePhoto: 'Contacts' } });
    }
    await setDoc(doc(db, 'chats/c1'), { type: 'direct', members: ['alice', 'bob'], admins: [] });
    await setDoc(doc(db, 'chats/g1'), { type: 'group', members: ['alice', 'bob'], admins: ['alice'], settings: { onlyAdminsCanSend: true } });
    await setDoc(doc(db, 'chats/c1/messages/m1'), { senderId: 'alice', type: 'text', text: 'hi', createdAt: Timestamp.now(), deliveredTo: {}, readBy: {}, reactions: {} });
    await setDoc(doc(db, 'users/alice/inbox/c1'), { chatId: 'c1', unreadCount: 3, pinned: false });
    await setDoc(doc(db, 'statuses/s1'), {
      ownerId: 'alice', type: 'text', text: 'hello', viewers: ['bob'],
      createdAt: Timestamp.now(), expiresAt: Timestamp.fromMillis(Date.now() + 3600_000),
    });
    await setDoc(doc(db, 'phoneIndex/+27820000001'), { uid: 'alice' });
  });
});

/** A sign-in that passed the login face check (auth_time listed in faceSessions). */
const AUTH_TIME = 1_700_000_000;
const as = (uid: string, claims: Record<string, unknown> = {}) =>
  env.authenticatedContext(uid, { auth_time: AUTH_TIME, faceSessions: [AUTH_TIME], ...claims } as never);

const newMessage = (senderId: string, extra: Record<string, unknown> = {}) => ({
  senderId, type: 'text', text: 'hello', createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {}, ...extra,
});

describe('messages', () => {
  it('members can send as themselves', async () => {
    await assertSucceeds(setDoc(doc(as('bob').firestore(), 'chats/c1/messages/m2'), newMessage('bob')));
  });
  it('cannot spoof the sender', async () => {
    await assertFails(setDoc(doc(as('bob').firestore(), 'chats/c1/messages/m2'), newMessage('alice')));
  });
  it('non-members can neither read nor write', async () => {
    const eve = as('eve').firestore();
    await assertFails(getDoc(doc(eve, 'chats/c1/messages/m1')));
    await assertFails(getDocs(collection(eve, 'chats/c1/messages')));
    await assertFails(setDoc(doc(eve, 'chats/c1/messages/m3'), newMessage('eve')));
  });
  it('cannot create system or call messages, or pre-filled receipts', async () => {
    const bob = as('bob').firestore();
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/x1'), newMessage('bob', { type: 'system' })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/x2'), newMessage('bob', { readBy: { alice: true } })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/x3'), newMessage('bob', { media: { path: 'chats/other/media/x.jpg' }, type: 'image', text: null })));
  });
  it('only admins can send when onlyAdminsCanSend is on', async () => {
    await assertFails(setDoc(doc(as('bob').firestore(), 'chats/g1/messages/a1'), newMessage('bob')));
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/g1/messages/a2'), newMessage('alice')));
  });
  it('recipients write only their own receipt and reaction keys', async () => {
    const bob = as('bob').firestore();
    await assertSucceeds(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'readBy.bob': serverTimestamp(), 'deliveredTo.bob': serverTimestamp() }));
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'readBy.alice': serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'reactions.bob': '👍' }));
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'reactions.alice': '👍' }));
    await assertSucceeds(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'reactions.bob': deleteField() }));
  });
  it('a receipt is added once, by its owner, with the server time', async () => {
    const bob = as('bob').firestore();
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'deliveredTo.bob': Timestamp.fromMillis(0) }));
    await assertSucceeds(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'deliveredTo.bob': serverTimestamp() }));
    // Not again, and not taken back.
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'deliveredTo.bob': serverTimestamp() }));
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'deliveredTo.bob': deleteField() }));
    // The sender cannot mark their own message delivered or read.
    await assertFails(updateDoc(doc(as('alice').firestore(), 'chats/c1/messages/m1'), { 'readBy.alice': serverTimestamp() }));
  });
  it('read receipts off: no readBy in one-to-one chats, delivery still works', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/bob/private/settings'), { privacy: { readReceipts: false } });
      await setDoc(doc(ctx.firestore(), 'chats/g1/messages/gm'), { senderId: 'alice', type: 'text', text: 'hi', createdAt: Timestamp.now(), deliveredTo: {}, readBy: {}, reactions: {} });
    });
    const bob = as('bob').firestore();
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'readBy.bob': serverTimestamp(), 'deliveredTo.bob': serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(bob, 'chats/c1/messages/m1'), { 'deliveredTo.bob': serverTimestamp() }));
    // Groups always have read receipts (WhatsApp).
    await assertSucceeds(updateDoc(doc(bob, 'chats/g1/messages/gm'), { 'readBy.bob': serverTimestamp() }));
  });
  it('voice messages: the recipient reports played once', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'chats/c1/messages/v1'), { senderId: 'alice', type: 'voice', media: { path: 'chats/c1/voice/a.m4a' }, createdAt: Timestamp.now(), deliveredTo: {}, readBy: {}, reactions: {} });
    });
    await assertFails(updateDoc(doc(as('alice').firestore(), 'chats/c1/messages/v1'), { 'playedBy.alice': serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(as('bob').firestore(), 'chats/c1/messages/v1'), { 'playedBy.bob': serverTimestamp() }));
    await assertFails(updateDoc(doc(as('bob').firestore(), 'chats/c1/messages/m1'), { 'playedBy.bob': serverTimestamp() }));
  });
  it('privateReadAt on my inbox row is the server time', async () => {
    const alice = as('alice').firestore();
    await assertFails(updateDoc(doc(alice, 'users/alice/inbox/c1'), { privateReadAt: Timestamp.fromMillis(0) }));
    await assertSucceeds(updateDoc(doc(alice, 'users/alice/inbox/c1'), { privateReadAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(alice, 'users/alice/inbox/c1'), { lastStatus: { id: 'm1', status: 'read' } }));
  });
  it('only the sender edits or deletes for everyone', async () => {
    const bob = as('bob').firestore();
    const alice = as('alice').firestore();
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { text: 'edited by bob', edited: true, editedAt: serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(alice, 'chats/c1/messages/m1'), { text: 'edited', edited: true, editedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { deletedForEveryone: true, deletedAt: serverTimestamp(), text: null }));
    await assertSucceeds(updateDoc(doc(alice, 'chats/c1/messages/m1'), { deletedForEveryone: true, deletedAt: serverTimestamp(), text: null, media: null }));
  });
  it('anyone in the chat may delete for themselves only', async () => {
    const bob = as('bob').firestore();
    await assertSucceeds(updateDoc(doc(bob, 'chats/c1/messages/m1'), { deletedFor: ['bob'] }));
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { deletedFor: ['bob', 'alice'] }));
  });
  it('messages are never hard-deleted by clients', async () => {
    const { deleteDoc } = await import('firebase/firestore');
    await assertFails(deleteDoc(doc(as('alice').firestore(), 'chats/c1/messages/m1')));
  });
});

describe('chats, inbox and server-only data', () => {
  it('chat documents are read-only for clients', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(getDoc(doc(alice, 'chats/c1')));
    await assertFails(updateDoc(doc(alice, 'chats/c1'), { members: ['alice', 'bob', 'eve'] }));
    await assertFails(setDoc(doc(as('eve').firestore(), 'chats/c9'), { type: 'direct', members: ['eve', 'alice'] }));
  });
  it('the inbox owner may only reset unread and change their own view', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(updateDoc(doc(alice, 'users/alice/inbox/c1'), { unreadCount: 0, pinned: true }));
    await assertFails(updateDoc(doc(alice, 'users/alice/inbox/c1'), { unreadCount: 5 }));
    await assertFails(updateDoc(doc(alice, 'users/alice/inbox/c1'), { lastMessage: { text: 'forged' } }));
    await assertFails(getDoc(doc(as('bob').firestore(), 'users/alice/inbox/c1')));
  });
  it('server-only collections are closed', async () => {
    const alice = as('alice').firestore();
    await assertFails(getDoc(doc(alice, 'phoneIndex/+27820000001')));
    await assertFails(setDoc(doc(alice, 'otpChallenges/x'), { code: '1' }));
    await assertFails(setDoc(doc(alice, 'users/alice/peers/eve'), { since: 1 }));
    await assertFails(setDoc(doc(alice, 'users/alice/stats/counters'), { messagesSent: 1000 }));
  });
  it('profiles: owners edit allowed fields only', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(updateDoc(doc(alice, 'users/alice'), { about: 'new', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(alice, 'users/alice'), { accountType: 'business', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(alice, 'users/alice'), { phoneNumber: '+1555', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(alice, 'users/bob'), { about: 'pwned', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(alice, 'users/alice'), { business: { name: 'x' }, updatedAt: serverTimestamp() }));
  });
  it('catalogue and broadcast lists are Business-only', async () => {
    await assertSucceeds(setDoc(doc(as('bob').firestore(), 'users/bob/catalogItems/i1'), { name: 'Cake', price: 'R50' }));
    await assertFails(setDoc(doc(as('alice').firestore(), 'users/alice/catalogItems/i1'), { name: 'Cake', price: 'R50' }));
    await assertFails(setDoc(doc(as('alice').firestore(), 'users/alice/broadcastLists/l1'), { name: 'All', recipients: [] }));
  });
});

describe('statuses', () => {
  it('only chosen viewers and the owner can read', async () => {
    await assertSucceeds(getDoc(doc(as('bob').firestore(), 'statuses/s1')));
    await assertSucceeds(getDoc(doc(as('alice').firestore(), 'statuses/s1')));
    await assertFails(getDoc(doc(as('eve').firestore(), 'statuses/s1')));
  });
  it('rejects statuses that live longer than 24 h', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'statuses/s2'), {
      ownerId: 'alice', type: 'text', text: 'x', viewers: [], createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 48 * 3600_000),
    }));
    await assertSucceeds(setDoc(doc(alice, 'statuses/s3'), {
      ownerId: 'alice', type: 'text', text: 'x', viewers: ['bob'], createdAt: serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 23 * 3600_000),
    }));
  });
  it('views are recorded only by allowed viewers', async () => {
    await assertSucceeds(setDoc(doc(as('bob').firestore(), 'statuses/s1/views/bob'), { viewedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as('eve').firestore(), 'statuses/s1/views/eve'), { viewedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(as('bob').firestore(), 'statuses/s1/views/eve'), { viewedAt: serverTimestamp() }));
  });
  it('allows the feed and my-status list queries the app runs', async () => {
    const bob = as('bob').firestore();
    await assertSucceeds(getDocs(query(
      collection(bob, 'statuses'),
      where('viewers', 'array-contains', 'bob'),
      // The bound must not be earlier than the server's request.time, so the
      // app queries a minute ahead of its own clock.
      where('expiresAt', '>', Timestamp.fromMillis(Date.now() + 60_000)),
    )));
    const alice = as('alice').firestore();
    await assertSucceeds(getDocs(query(collection(alice, 'statuses'), where('ownerId', '==', 'alice'))));
    // Without the viewer constraint the query could return other people's statuses.
    await assertFails(getDocs(query(collection(bob, 'statuses'), where('expiresAt', '>', Timestamp.now()))));
  });
  it('companions do not record views', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/bob/linkedDevices/tab1'), { isCompanion: true, name: 'iPad' });
    });
    const companion = env.authenticatedContext('bob', { companion: true, deviceId: 'tab1' } as never).firestore();
    await assertSucceeds(getDoc(doc(companion, 'statuses/s1')));
    await assertFails(setDoc(doc(companion, 'statuses/s1/views/bob'), { viewedAt: serverTimestamp() }));
  });
});

describe('status polls, questions, link taps and counters', () => {
  const future = (ms: number) => Timestamp.fromMillis(Date.now() + ms);
  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      // s1 (alice, viewers: bob) exists; carol is a second viewer on s2.
      await setDoc(doc(ctx.firestore(), 'users/carol'), { uid: 'carol', displayName: 'carol', accountType: 'personal' });
      await setDoc(doc(ctx.firestore(), 'statuses/s2'), {
        ownerId: 'alice', type: 'image', viewers: ['bob', 'carol'], createdAt: Timestamp.now(), expiresAt: future(3600_000),
        interactives: [{ id: 'p1', kind: 'poll', text: 'Q', options: ['A', 'B'] }],
      });
    });
  });

  it('a viewer votes once; the vote cannot be changed or retracted', async () => {
    const bob = as('bob').firestore();
    await assertSucceeds(setDoc(doc(bob, 'statuses/s2/pollVotes/bob'), { stickerId: 'p1', option: 1, voterName: 'Bob', at: serverTimestamp() }));
    await assertFails(setDoc(doc(bob, 'statuses/s2/pollVotes/bob'), { stickerId: 'p1', option: 0, voterName: 'Bob', at: serverTimestamp() }));
    await assertFails(deleteDoc(doc(bob, 'statuses/s2/pollVotes/bob')));
  });

  it('votes are only for viewers, for themselves, with a valid option', async () => {
    const vote = (option: number) => ({ stickerId: 'p1', option, at: serverTimestamp() });
    await assertFails(setDoc(doc(as('eve').firestore(), 'statuses/s2/pollVotes/eve'), vote(0)));
    await assertFails(setDoc(doc(as('bob').firestore(), 'statuses/s2/pollVotes/carol'), vote(0)));
    await assertFails(setDoc(doc(as('bob').firestore(), 'statuses/s2/pollVotes/bob'), vote(4)));
    await assertFails(setDoc(doc(as('bob').firestore(), 'statuses/s2/pollVotes/bob'), vote(-1)));
    // The owner cannot vote on their own poll.
    await assertFails(setDoc(doc(as('alice').firestore(), 'statuses/s2/pollVotes/alice'), vote(0)));
    await assertFails(setDoc(doc(as('bob').firestore(), 'statuses/s2/pollVotes/bob'), { ...vote(0), extra: 1 }));
  });

  it('the owner reads every vote; a viewer reads only their own', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'statuses/s2/pollVotes/bob'), { stickerId: 'p1', option: 0, at: Timestamp.now() });
      await setDoc(doc(ctx.firestore(), 'statuses/s2/pollVotes/carol'), { stickerId: 'p1', option: 1, at: Timestamp.now() });
    });
    await assertSucceeds(getDocs(collection(as('alice').firestore(), 'statuses/s2/pollVotes')));
    await assertSucceeds(getDoc(doc(as('bob').firestore(), 'statuses/s2/pollVotes/bob')));
    await assertFails(getDoc(doc(as('bob').firestore(), 'statuses/s2/pollVotes/carol')));
    await assertFails(getDocs(collection(as('bob').firestore(), 'statuses/s2/pollVotes')));
    await assertFails(getDoc(doc(as('eve').firestore(), 'statuses/s2/pollVotes/bob')));
  });

  it('viewers see the live counts on the status itself (pollCounts), which only functions write', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await updateDoc(doc(ctx.firestore(), 'statuses/s2'), { 'pollCounts.p1.0': 3 });
    });
    const snap = await getDoc(doc(as('carol').firestore(), 'statuses/s2'));
    if (snap.get('pollCounts.p1.0') !== 3) throw new Error('pollCounts not readable by a viewer');
    await assertFails(updateDoc(doc(as('alice').firestore(), 'statuses/s2'), { 'pollCounts.p1.0': 99 }));
    await assertFails(updateDoc(doc(as('carol').firestore(), 'statuses/s2'), { 'pollCounts.p1.1': 99 }));
  });

  it('answers: a viewer writes their own (and may reword it), only the owner reads them all', async () => {
    const ans = (text: string) => ({ stickerId: 'q1', text, name: 'Bob', at: serverTimestamp() });
    const bob = as('bob').firestore();
    await assertSucceeds(setDoc(doc(bob, 'statuses/s2/answers/bob'), ans('Pizza')));
    await assertSucceeds(setDoc(doc(bob, 'statuses/s2/answers/bob'), ans('Sushi')));
    await assertFails(setDoc(doc(bob, 'statuses/s2/answers/bob'), ans('')));
    await assertFails(setDoc(doc(bob, 'statuses/s2/answers/bob'), ans('x'.repeat(501))));
    await assertFails(setDoc(doc(bob, 'statuses/s2/answers/carol'), ans('as carol')));
    await assertFails(setDoc(doc(as('eve').firestore(), 'statuses/s2/answers/eve'), ans('hi')));
    await assertSucceeds(getDocs(collection(as('alice').firestore(), 'statuses/s2/answers')));
    await assertSucceeds(getDoc(doc(bob, 'statuses/s2/answers/bob')));
    await assertFails(getDoc(doc(as('carol').firestore(), 'statuses/s2/answers/bob')));
    await assertFails(getDocs(collection(as('carol').firestore(), 'statuses/s2/answers')));
  });

  it('link taps count up one at a time and only for viewers', async () => {
    const bob = as('bob').firestore();
    const tap = doc(bob, 'statuses/s2/linkTaps/bob');
    await assertFails(setDoc(tap, { stickerId: 'l1', taps: 5, at: serverTimestamp() }));
    await assertSucceeds(setDoc(tap, { stickerId: 'l1', taps: 1, at: serverTimestamp() }));
    await assertFails(updateDoc(tap, { taps: 7, at: serverTimestamp() }));
    await assertSucceeds(updateDoc(tap, { taps: 2, at: serverTimestamp() }));
    await assertFails(updateDoc(tap, { taps: 1, at: serverTimestamp() }));
    await assertFails(setDoc(doc(as('eve').firestore(), 'statuses/s2/linkTaps/eve'), { stickerId: 'l1', taps: 1, at: serverTimestamp() }));
    await assertSucceeds(getDoc(doc(as('alice').firestore(), 'statuses/s2/linkTaps/bob')));
    await assertFails(getDoc(doc(as('carol').firestore(), 'statuses/s2/linkTaps/bob')));
  });

  it('insights counters (meta/stats) are for the owner, written by functions only', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'statuses/s2/meta/stats'), { views: 2 });
    });
    await assertSucceeds(getDoc(doc(as('alice').firestore(), 'statuses/s2/meta/stats')));
    await assertFails(getDoc(doc(as('bob').firestore(), 'statuses/s2/meta/stats')));
    await assertFails(setDoc(doc(as('alice').firestore(), 'statuses/s2/meta/stats'), { views: 999 }));
  });

  it('a status may carry live stickers and audio (limits apply)', async () => {
    const alice = as('alice').firestore();
    const base = { ownerId: 'alice', type: 'image', viewers: ['bob'], createdAt: serverTimestamp(), expiresAt: future(23 * 3600_000) };
    await assertSucceeds(setDoc(doc(alice, 'statuses/n1'), {
      ...base, interactives: [{ id: 'a', kind: 'link', url: 'https://x.co' }], audioPath: 'statuses/alice/n1/clip.mp4', audioName: 'Song', audioStartMs: 0, audioMs: 15000,
    }));
    await assertFails(setDoc(doc(alice, 'statuses/n2'), { ...base, interactives: Array.from({ length: 9 }, (_, i) => ({ id: `s${i}`, kind: 'link' })) }));
    await assertFails(setDoc(doc(alice, 'statuses/n3'), { ...base, audioPath: 'statuses/someoneelse/n3/clip.mp4' }));
    await assertFails(setDoc(doc(alice, 'statuses/n4'), { ...base, pollCounts: { p: { '0': 100 } } }));
  });
});

describe('close friends', () => {
  const future = (ms: number) => Timestamp.fromMillis(Date.now() + ms);
  const status = (viewers: string[], extra: Record<string, unknown> = {}) => ({
    ownerId: 'alice', type: 'text', text: 'just for you', viewers, createdAt: serverTimestamp(), expiresAt: future(3600_000), ...extra,
  });

  it('the list is private to its owner and validated', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'users/alice/private/closeFriends'), { uids: ['bob'], updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(alice, 'users/alice/private/closeFriends'), { uids: 'bob', updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(alice, 'users/alice/private/closeFriends'), { uids: Array.from({ length: 501 }, (_, i) => `u${i}`), updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(alice, 'users/alice/private/closeFriends'), { uids: [], updatedAt: serverTimestamp(), extra: 1 }));
    await assertFails(getDoc(doc(as('bob').firestore(), 'users/alice/private/closeFriends')));
    await assertSucceeds(getDoc(doc(alice, 'users/alice/private/closeFriends')));
  });

  it('a close friends status can only be seen by people on the list', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/alice/private/closeFriends'), { uids: ['bob', 'carol'], updatedAt: Timestamp.now() });
    });
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'statuses/cf1'), status(['bob'], { closeFriends: true, audience: 'closeFriends' })));
    await assertSucceeds(setDoc(doc(alice, 'statuses/cf2'), status(['bob', 'carol'], { closeFriends: true })));
    await assertFails(setDoc(doc(alice, 'statuses/cf3'), status(['bob', 'eve'], { closeFriends: true })));
    // Without the flag it is an ordinary status.
    await assertSucceeds(setDoc(doc(alice, 'statuses/cf4'), status(['bob', 'eve'])));
    // Only listed people can read it.
    await assertSucceeds(getDoc(doc(as('bob').firestore(), 'statuses/cf1')));
    await assertFails(getDoc(doc(as('eve').firestore(), 'statuses/cf1')));
  });

  it('with no list at all, close friends is refused', async () => {
    await assertFails(setDoc(doc(as('alice').firestore(), 'statuses/cf5'), status(['bob'], { closeFriends: true })));
  });

  it('the close friends flag cannot be switched off afterwards', async () => {
    // The owner may change caption and viewers only; the flag stays.
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'statuses/cf6'), { ownerId: 'alice', type: 'text', viewers: ['bob'], closeFriends: true, createdAt: Timestamp.now(), expiresAt: future(3600_000) });
    });
    await assertFails(updateDoc(doc(as('alice').firestore(), 'statuses/cf6'), { closeFriends: false }));
  });
});

describe('scheduled statuses', () => {
  const future = (ms: number) => Timestamp.fromMillis(Date.now() + ms);
  const scheduled = (extra: Record<string, unknown> = {}) => ({
    ownerId: 'alice', ownerName: 'alice', type: 'text', text: 'later', viewers: ['bob'], backgroundColor: 1, textColor: 2,
    createdAt: serverTimestamp(), publishAt: future(2 * 3600_000), ...extra,
  });

  it('the owner schedules, reads, reschedules and cancels', async () => {
    const alice = as('alice').firestore();
    const ref = doc(alice, 'users/alice/scheduledStatuses/s1');
    await assertSucceeds(setDoc(ref, scheduled()));
    await assertSucceeds(getDoc(ref));
    await assertSucceeds(updateDoc(ref, { publishAt: future(5 * 3600_000) }));
    await assertFails(updateDoc(ref, { text: 'changed' }));
    await assertFails(updateDoc(ref, { publishAt: future(-1000) }));
    await assertSucceeds(deleteDoc(ref));
  });

  it('the time must be in the future and within 30 days', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'users/alice/scheduledStatuses/s2'), scheduled({ publishAt: future(-60_000) })));
    await assertFails(setDoc(doc(alice, 'users/alice/scheduledStatuses/s3'), scheduled({ publishAt: future(31 * 24 * 3600_000) })));
    await assertSucceeds(setDoc(doc(alice, 'users/alice/scheduledStatuses/s4'), scheduled({ publishAt: future(29 * 24 * 3600_000) })));
  });

  it('nobody else can read or write them, and they must be my own', async () => {
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'users/alice/scheduledStatuses/s5'), scheduled()));
    await assertFails(getDoc(doc(as('bob').firestore(), 'users/alice/scheduledStatuses/s5')));
    await assertFails(setDoc(doc(as('bob').firestore(), 'users/alice/scheduledStatuses/s6'), scheduled()));
    await assertFails(setDoc(doc(as('alice').firestore(), 'users/alice/scheduledStatuses/s7'), scheduled({ ownerId: 'bob' })));
    await assertFails(setDoc(doc(as('alice').firestore(), 'users/alice/scheduledStatuses/s8'), scheduled({ mediaPath: 'statuses/bob/x/y.jpg' })));
    await assertFails(setDoc(doc(as('alice').firestore(), 'users/alice/scheduledStatuses/s9'), scheduled({ expiresAt: future(1000) })));
  });
});

describe('session gate (login face check, linked devices)', () => {
  it('locks a sign-in until its face check passed', async () => {
    // Fresh OTP sign-in: auth_time not in faceSessions yet.
    const pending = env.authenticatedContext('alice', { auth_time: AUTH_TIME + 50, faceSessions: [AUTH_TIME] } as never).firestore();
    await assertFails(getDoc(doc(pending, 'users/alice')));
    await assertFails(getDoc(doc(pending, 'chats/c1')));
    await assertSucceeds(getDoc(doc(as('alice').firestore(), 'chats/c1')));
  });
  it('accepts exempt sign-ins (faceOk developer claim)', async () => {
    const exempt = env.authenticatedContext('alice', { auth_time: 5, faceOk: true } as never).firestore();
    await assertSucceeds(getDoc(doc(exempt, 'chats/c1')));
  });
  it('refuses anonymous pairing sessions', async () => {
    const anon = env.authenticatedContext('anon1', { firebase: { sign_in_provider: 'anonymous' } } as never).firestore();
    await assertFails(getDoc(doc(anon, 'users/alice')));
  });
  it('refuses a companion once the owner removed it', async () => {
    const removed = env.authenticatedContext('bob', { companion: true, deviceId: 'gone' } as never).firestore();
    await assertFails(getDoc(doc(removed, 'chats/c1')));
    await assertFails(getDoc(doc(removed, 'users/bob/linkedDevices/gone')));
  });
  it('linked devices and the face record are server-written', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(getDoc(doc(alice, 'users/alice/linkedDevices/x')));
    await assertFails(setDoc(doc(alice, 'users/alice/linkedDevices/x'), { isCompanion: true }));
    await assertFails(setDoc(doc(alice, 'users/alice/private/face'), { enrolled: true }));
    await assertFails(getDoc(doc(as('bob').firestore(), 'users/alice/linkedDevices/x')));
  });
});

describe('catalog orders', () => {
  const newOrder = (extra: Record<string, unknown> = {}) => ({
    customerId: 'alice', customerName: 'Alice', sellerId: 'bob', sellerName: 'Bob',
    items: [{ itemId: 'i1', name: 'Cake', priceText: 'R50', unitPrice: 50, qty: 2 }],
    subtotal: 100, deliveryFee: 0, total: 100, currency: 'ZAR', status: 'pending',
    payment: { method: 'card', reference: 'CC-TEST', last4: '4242', demo: true },
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(), statusAt: { pending: serverTimestamp() },
    ...extra,
  });
  it('the customer places an order with the business in the chat', async () => {
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/c1/orders/o1'), newOrder()));
    await assertSucceeds(getDoc(doc(as('bob').firestore(), 'chats/c1/orders/o1')));
  });
  it('cannot order for someone else, from themselves, already moved on, or from outside the chat', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'chats/c1/orders/o2'), newOrder({ customerId: 'bob', sellerId: 'alice' })));
    await assertFails(setDoc(doc(alice, 'chats/c1/orders/o3'), newOrder({ sellerId: 'alice' })));
    await assertFails(setDoc(doc(alice, 'chats/c1/orders/o4'), newOrder({ status: 'delivered' })));
    await assertFails(setDoc(doc(alice, 'chats/c1/orders/o5'), newOrder({ sellerId: 'eve' })));
    await assertFails(setDoc(doc(as('eve').firestore(), 'chats/c1/orders/o6'), newOrder({ customerId: 'eve' })));
    await assertFails(getDoc(doc(as('eve').firestore(), 'chats/c1/orders/o1')));
  });
  it('only the business moves the status; the customer may cancel while pending', async () => {
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/c1/orders/o1'), newOrder()));
    const move = (status: string) => ({ status, updatedAt: serverTimestamp(), [`statusAt.${status}`]: serverTimestamp() });
    await assertFails(updateDoc(doc(as('alice').firestore(), 'chats/c1/orders/o1'), move('delivered')));
    await assertFails(updateDoc(doc(as('bob').firestore(), 'chats/c1/orders/o1'), { ...move('confirmed'), total: 1 }));
    await assertSucceeds(updateDoc(doc(as('bob').firestore(), 'chats/c1/orders/o1'), move('confirmed')));
    // Confirmed: too late for the customer to cancel.
    await assertFails(updateDoc(doc(as('alice').firestore(), 'chats/c1/orders/o1'), move('cancelled')));
    await assertSucceeds(updateDoc(doc(as('bob').firestore(), 'chats/c1/orders/o1'), move('shipped')));
  });
  it('the customer can cancel a pending order', async () => {
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/c1/orders/o1'), newOrder()));
    await assertSucceeds(updateDoc(doc(as('alice').firestore(), 'chats/c1/orders/o1'),
      { status: 'cancelled', updatedAt: serverTimestamp(), 'statusAt.cancelled': serverTimestamp() }));
  });
});

describe('hidden group messages', () => {
  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await setDoc(doc(db, 'users/carol'), { uid: 'carol', displayName: 'carol', accountType: 'personal' });
      await setDoc(doc(db, 'chats/g2'), { type: 'group', members: ['alice', 'bob', 'carol'], admins: ['alice'] });
    });
  });
  const hidden = (senderId: string, audience: string[], extra: Record<string, unknown> = {}) => ({
    senderId, type: 'text', text: 'surprise!', audience, createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {}, ...extra,
  });
  it('the audience reads it; the member left out cannot read or list it', async () => {
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/g2/hidden/h1'), hidden('alice', ['alice', 'bob'])));
    await assertSucceeds(getDoc(doc(as('bob').firestore(), 'chats/g2/hidden/h1')));
    await assertSucceeds(getDocs(query(collection(as('bob').firestore(), 'chats/g2/hidden'), where('audience', 'array-contains', 'bob'))));
    await assertFails(getDoc(doc(as('carol').firestore(), 'chats/g2/hidden/h1')));
    await assertFails(getDocs(collection(as('carol').firestore(), 'chats/g2/hidden')));
    await assertFails(getDocs(query(collection(as('carol').firestore(), 'chats/g2/hidden'), where('audience', 'array-contains', 'bob'))));
  });
  it('only to members, including the sender, in groups', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'chats/g2/hidden/h2'), hidden('alice', ['bob', 'carol'])));
    await assertFails(setDoc(doc(alice, 'chats/g2/hidden/h3'), hidden('alice', ['alice', 'eve'])));
    await assertFails(setDoc(doc(alice, 'chats/g2/hidden/h4'), hidden('bob', ['alice', 'bob'])));
    await assertFails(setDoc(doc(alice, 'chats/c1/hidden/h5'), hidden('alice', ['alice', 'bob'])));
  });
  it('a reply keeps the audience of the message it answers', async () => {
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/g2/hidden/h1'), hidden('alice', ['alice', 'bob'])));
    const reply = { messageId: 'h1', senderId: 'alice', type: 'text', text: 'surprise!' };
    await assertFails(setDoc(doc(as('bob').firestore(), 'chats/g2/hidden/r1'), hidden('bob', ['alice', 'bob', 'carol'], { replyTo: reply })));
    await assertSucceeds(setDoc(doc(as('bob').firestore(), 'chats/g2/hidden/r2'), hidden('bob', ['bob', 'alice'], { replyTo: reply })));
  });
  it('receipts and reactions from the audience; nobody else', async () => {
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/g2/hidden/h1'), hidden('alice', ['alice', 'bob'])));
    await assertSucceeds(updateDoc(doc(as('bob').firestore(), 'chats/g2/hidden/h1'), { 'readBy.bob': serverTimestamp(), 'deliveredTo.bob': serverTimestamp() }));
    await assertSucceeds(updateDoc(doc(as('bob').firestore(), 'chats/g2/hidden/h1'), { 'reactions.bob': '🎉' }));
    await assertFails(updateDoc(doc(as('carol').firestore(), 'chats/g2/hidden/h1'), { 'reactions.carol': '👀' }));
    await assertFails(updateDoc(doc(as('bob').firestore(), 'chats/g2/hidden/h1'), { audience: ['alice', 'bob', 'carol'] }));
  });
});

describe('hidden messages in admin-only groups', () => {
  it('follows "only admins can send"', async () => {
    const msg = (senderId: string) => ({ senderId, type: 'text', text: 'x', audience: ['alice', 'bob'], createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {} });
    await assertFails(setDoc(doc(as('bob').firestore(), 'chats/g1/hidden/a1'), msg('bob')));
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/g1/hidden/a2'), msg('alice')));
  });
});

describe('business plan', () => {
  it('only the server sets my plan; I can read it', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'users/alice/private/plan'), { plan: 'team', status: 'active' }));
    await assertSucceeds(setDoc(doc(alice, 'users/alice/private/backup'), { at: serverTimestamp(), bytes: 1, messages: 1, media: 0 }));
    await assertSucceeds(getDoc(doc(alice, 'users/alice/private/plan')));
  });
});

describe('hidden photos and voice notes', () => {
  it('a file from this chat, to the audience only', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'chats/g3'), { type: 'group', members: ['alice', 'bob', 'eve'], admins: ['alice'] });
    });
    const base = { senderId: 'alice', audience: ['alice', 'bob'], createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {} };
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'chats/g3/hidden/p1'), { ...base, type: 'image', text: null, media: { path: 'chats/g3/media/a.jpg' } }));
    await assertSucceeds(setDoc(doc(alice, 'chats/g3/hidden/v1'), { ...base, type: 'voice', media: { path: 'chats/g3/voice/a.m4a', durationMs: 3000 } }));
    await assertFails(setDoc(doc(alice, 'chats/g3/hidden/p2'), { ...base, type: 'image', media: { path: 'chats/other/media/a.jpg' } }));
    await assertFails(setDoc(doc(alice, 'chats/g3/hidden/p3'), { ...base, type: 'image' }));
    await assertFails(getDoc(doc(as('eve').firestore(), 'chats/g3/hidden/p1')));
  });
});

describe('stickers', () => {
  const stickerDoc = (uid: string, extra: Record<string, unknown> = {}) => ({
    path: `stickers/${uid}/s1.png`, kind: 'image', width: 512, height: 512, createdAt: serverTimestamp(), ...extra,
  });
  const stickerMessage = (senderId: string, extra: Record<string, unknown> = {}) => ({
    senderId, type: 'sticker', createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
    sticker: { path: 'stickers/alice/s1.png', kind: 'image', w: 512, h: 512 }, ...extra,
  });

  it('only I can read and add to my collection, with my own folder path', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'users/alice/stickers/s1'), stickerDoc('alice')));
    await assertSucceeds(getDoc(doc(alice, 'users/alice/stickers/s1')));
    await assertFails(getDoc(doc(as('bob').firestore(), 'users/alice/stickers/s1')));
    await assertFails(setDoc(doc(as('bob').firestore(), 'users/alice/stickers/s2'), stickerDoc('alice')));
    // Someone else's folder, a bad kind, extra keys and a past time are refused.
    await assertFails(setDoc(doc(alice, 'users/alice/stickers/s3'), stickerDoc('alice', { path: 'stickers/bob/s1.png' })));
    await assertFails(setDoc(doc(alice, 'users/alice/stickers/s4'), stickerDoc('alice', { kind: 'audio' })));
    await assertFails(setDoc(doc(alice, 'users/alice/stickers/s5'), stickerDoc('alice', { extra: 1 })));
    await assertFails(setDoc(doc(alice, 'users/alice/stickers/s6'), stickerDoc('alice', { createdAt: Timestamp.fromMillis(0) })));
  });

  it('a video sticker can keep its play window', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'users/alice/stickers/v1'), stickerDoc('alice', { path: 'stickers/alice/v1.mp4', kind: 'video', startMs: 1000, endMs: 6000 })));
  });

  it('I can delete mine, but not edit one', async () => {
    const { deleteDoc } = await import('firebase/firestore');
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/alice/stickers/s1'), { path: 'stickers/alice/s1.png', kind: 'image', width: 512, height: 512, createdAt: Timestamp.now() });
    });
    const alice = as('alice').firestore();
    await assertFails(updateDoc(doc(alice, 'users/alice/stickers/s1'), { width: 100 }));
    await assertFails(deleteDoc(doc(as('bob').firestore(), 'users/alice/stickers/s1')));
    await assertSucceeds(deleteDoc(doc(alice, 'users/alice/stickers/s1')));
  });

  it('members send a sticker message; nothing else rides along', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'chats/c1/messages/st1'), stickerMessage('alice')));
    await assertSucceeds(setDoc(doc(alice, 'chats/c1/messages/st2'), stickerMessage('alice', { sticker: { path: 'stickers/alice/v1.mp4', kind: 'video', w: 480, h: 480, startMs: 0, endMs: 5000 } })));
    // A sticker from a friend's folder is fine (forwarded or saved copy).
    await assertSucceeds(setDoc(doc(alice, 'chats/c1/messages/st3'), stickerMessage('alice', { sticker: { path: 'stickers/bob/x.webp', kind: 'image', w: 512, h: 512 } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/st4'), stickerMessage('alice', { sticker: { path: 'chats/c1/media/a.png', kind: 'image', w: 512, h: 512 } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/st5'), stickerMessage('alice', { sticker: { path: 'stickers/alice/s1.png', kind: 'image', w: 512, h: 512, x: 1 } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/st6'), stickerMessage('alice', { text: 'hello' })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/st7'), stickerMessage('alice', { sticker: null })));
    // The sticker map only belongs on sticker messages.
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/st8'), newMessage('alice', { sticker: { path: 'stickers/alice/s1.png', kind: 'image', w: 512, h: 512 } })));
    await assertFails(setDoc(doc(as('eve').firestore(), 'chats/c1/messages/st9'), stickerMessage('eve')));
  });

  it('a built-in pack sticker is just {pack, id}', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'chats/c1/messages/pk1'), stickerMessage('alice', { sticker: { pack: 'faces', id: 'happy' } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/pk2'), stickerMessage('alice', { sticker: { pack: 'faces' } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/pk3'), stickerMessage('alice', { sticker: { pack: 'faces', id: 'happy', path: 'stickers/alice/s1.png' } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/pk4'), stickerMessage('alice', { sticker: { pack: '../x', id: 'happy' } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/pk5'), stickerMessage('alice', { sticker: { pack: 'faces', id: 5 } })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/pk6'), newMessage('alice', { sticker: { pack: 'faces', id: 'happy' } })));
  });
  it('the sender can delete a sticker message for everyone', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'chats/c1/messages/st1'), { ...stickerMessage('alice'), createdAt: Timestamp.now() });
    });
    await assertSucceeds(updateDoc(doc(as('alice').firestore(), 'chats/c1/messages/st1'), { deletedForEveryone: true, deletedAt: serverTimestamp(), text: null, media: null, sticker: null }));
  });
});
describe('profile look (effect, header theme, animated photo)', () => {
  const look = (extra: Record<string, unknown> = {}) => ({ look: { effect: 'aurora', theme: 'gold', video: 'avatars/alice/a.mp4', ...extra }, updatedAt: serverTimestamp() });
  it('I can set my own look', async () => {
    await assertSucceeds(updateDoc(doc(as('alice').firestore(), 'users/alice'), look()));
    await assertSucceeds(updateDoc(doc(as('alice').firestore(), 'users/alice'), look({ effect: 'none', theme: null, video: null })));
  });
  it('is validated: known effect and theme, my own avatars folder, no extra keys', async () => {
    const alice = doc(as('alice').firestore(), 'users/alice');
    await assertFails(updateDoc(alice, look({ effect: 'lasers' })));
    await assertFails(updateDoc(alice, look({ theme: 'neon' })));
    await assertFails(updateDoc(alice, look({ video: 'avatars/bob/a.mp4' })));
    await assertFails(updateDoc(alice, look({ video: 'chats/c1/media/a.mp4' })));
    await assertFails(updateDoc(alice, look({ extra: 1 })));
    await assertFails(updateDoc(alice, { look: 'aurora', updatedAt: serverTimestamp() }));
  });
  it('nobody else can change it, and other profile fields stay protected', async () => {
    await assertFails(updateDoc(doc(as('bob').firestore(), 'users/alice'), look()));
    await assertFails(updateDoc(doc(as('alice').firestore(), 'users/alice'), { ...look(), accountType: 'business' }));
  });
});
describe('starred messages', () => {
  const starred = (extra: Record<string, unknown> = {}) => ({
    chatId: 'c1', messageId: 'm1', senderId: 'bob', type: 'text', text: 'keep this',
    createdAt: Timestamp.now(), starredAt: serverTimestamp(), ...extra,
  });
  it('only I read and write my starred messages', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'users/alice/starred/m1'), starred()));
    await assertSucceeds(getDoc(doc(alice, 'users/alice/starred/m1')));
    await assertFails(getDoc(doc(as('bob').firestore(), 'users/alice/starred/m1')));
    await assertFails(setDoc(doc(as('bob').firestore(), 'users/alice/starred/m2'), starred({ messageId: 'm2' })));
  });
  it('is checked: id matches, server time, known keys, media summary only', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'users/alice/starred/m2'), starred({ messageId: 'other' })));
    await assertFails(setDoc(doc(alice, 'users/alice/starred/m1'), starred({ starredAt: Timestamp.fromMillis(0) })));
    await assertFails(setDoc(doc(alice, 'users/alice/starred/m1'), starred({ extra: 1 })));
    await assertFails(setDoc(doc(alice, 'users/alice/starred/m1'), starred({ text: 'x'.repeat(9000) })));
    await assertFails(setDoc(doc(alice, 'users/alice/starred/m1'), starred({ media: { path: 'chats/c1/media/a.jpg' } })));
    await assertSucceeds(setDoc(doc(alice, 'users/alice/starred/m3'), starred({ messageId: 'm3', type: 'image', text: null, media: { fileName: 'a.jpg', mimeType: 'image/jpeg', size: 10, durationMs: null } })));
  });
  it('I can unstar', async () => {
    const { deleteDoc } = await import('firebase/firestore');
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/alice/starred/m1'), starred({ starredAt: Timestamp.now() }));
    });
    await assertFails(deleteDoc(doc(as('bob').firestore(), 'users/alice/starred/m1')));
    await assertSucceeds(deleteDoc(doc(as('alice').firestore(), 'users/alice/starred/m1')));
  });
});
describe('view once photos and videos', () => {
  const media = (kind: string) => ({ path: `chats/c1/media/a.${kind === 'image' ? 'jpg' : 'mp4'}` });
  it('a single photo or video can be view once; an album item cannot', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'chats/c1/messages/p1'), newMessage('alice', { type: 'image', text: null, media: media('image'), viewOnce: true })));
    await assertSucceeds(setDoc(doc(alice, 'chats/c1/messages/p2'), newMessage('alice', { type: 'video', text: null, media: media('video'), viewOnce: true })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p3'), newMessage('alice', { type: 'image', text: null, media: media('image'), viewOnce: true, albumId: 'al1' })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p4'), newMessage('alice', { type: 'image', text: null, media: media('image'), viewOnce: false })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p5'), newMessage('alice', { type: 'file', text: null, media: { path: 'chats/c1/media/a.pdf' }, viewOnce: true })));
  });
  it('the recipient marks it opened once; the sender cannot', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'chats/c1/messages/p1'), { senderId: 'alice', type: 'image', media: media('image'), viewOnce: true, createdAt: Timestamp.now(), deliveredTo: {}, readBy: {}, reactions: {} });
    });
    await assertFails(updateDoc(doc(as('alice').firestore(), 'chats/c1/messages/p1'), { 'openedBy.alice': serverTimestamp() }));
    await assertFails(updateDoc(doc(as('eve').firestore(), 'chats/c1/messages/p1'), { 'openedBy.eve': serverTimestamp() }));
    const bob = as('bob').firestore();
    await assertSucceeds(updateDoc(doc(bob, 'chats/c1/messages/p1'), { 'openedBy.bob': serverTimestamp() }));
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/p1'), { 'openedBy.bob': serverTimestamp() }));
  });
});

// ─── Polls: anonymous votes, closing time, ranked ballots, scheduled polls ───
describe('polls', () => {
  const inHours = (h: number) => Timestamp.fromMillis(Date.now() + h * 3600_000);
  const options = [{ id: 'o0', text: 'A' }, { id: 'o1', text: 'B' }, { id: 'o2', text: 'C' }];
  const pollMsg = (poll: Record<string, unknown>) =>
    newMessage('alice', { type: 'poll', text: 'Lunch?', poll: { question: 'Lunch?', multiple: false, options, ...poll } });
  const seed = async (id: string, poll: Record<string, unknown>) =>
    env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), `chats/c1/messages/${id}`), {
        senderId: 'alice', type: 'poll', text: 'Lunch?', createdAt: Timestamp.now(), deliveredTo: {}, readBy: {}, reactions: {},
        poll: { question: 'Lunch?', multiple: false, options, ...poll },
      });
    });
  const ballot = (optionIds: string[]) => ({ optionIds, votedAt: serverTimestamp() });

  it('old polls (question, multiple, options) still send and take votes', async () => {
    const bob = as('bob').firestore();
    await assertSucceeds(setDoc(doc(as('alice').firestore(), 'chats/c1/messages/p1'), pollMsg({})));
    await assertSucceeds(setDoc(doc(bob, 'chats/c1/messages/p1/votes/bob'), ballot(['o1'])));
    await assertSucceeds(getDocs(collection(as('alice').firestore(), 'chats/c1/messages/p1/votes')));
  });
  it('accepts anonymous, ranked and closing time; refuses a bad poll', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(setDoc(doc(alice, 'chats/c1/messages/p2'), pollMsg({ anonymous: true, ranked: true, closesAt: inHours(2) })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p3'), pollMsg({ closesAt: Timestamp.fromMillis(Date.now() - 1000) })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p4'), pollMsg({ closesAt: inHours(24 * 40) })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p5'), pollMsg({ ranked: true, multiple: true })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p6'), pollMsg({ anonymous: 'yes' })));
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p7'), pollMsg({ sneaky: 1 })));
  });
  it('clients cannot write the tally themselves', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'chats/c1/messages/p8'), { ...pollMsg({}), pollTally: { voters: 99 } }));
    await seed('p9', {});
    await assertFails(updateDoc(doc(as('bob').firestore(), 'chats/c1/messages/p9'), { pollTally: { voters: 99 } }));
  });
  it('anonymous poll: a member reads only their own vote', async () => {
    await seed('a1', { anonymous: true });
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'chats/c1/messages/a1/votes/alice'), { optionIds: ['o0'], votedAt: Timestamp.now() });
      await setDoc(doc(ctx.firestore(), 'chats/c1/messages/a1/votes/bob'), { optionIds: ['o1'], votedAt: Timestamp.now() });
    });
    const bob = as('bob').firestore();
    await assertSucceeds(getDoc(doc(bob, 'chats/c1/messages/a1/votes/bob')));
    await assertFails(getDoc(doc(bob, 'chats/c1/messages/a1/votes/alice')));
    await assertFails(getDocs(collection(bob, 'chats/c1/messages/a1/votes')));
    await assertFails(getDoc(doc(as('eve').firestore(), 'chats/c1/messages/a1/votes/bob')));
  });
  it('open poll: members see who voted what', async () => {
    await seed('o1', {});
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'chats/c1/messages/o1/votes/alice'), { optionIds: ['o0'], votedAt: Timestamp.now() });
    });
    const bob = as('bob').firestore();
    await assertSucceeds(getDocs(collection(bob, 'chats/c1/messages/o1/votes')));
    await assertSucceeds(getDoc(doc(bob, 'chats/c1/messages/o1/votes/alice')));
  });
  it('refuses votes after closesAt, but allows them before', async () => {
    await seed('c1', { closesAt: Timestamp.fromMillis(Date.now() - 60_000) });
    await seed('c2', { closesAt: inHours(1) });
    const bob = as('bob').firestore();
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/c1/votes/bob'), ballot(['o0'])));
    await assertSucceeds(setDoc(doc(bob, 'chats/c1/messages/c2/votes/bob'), ballot(['o0'])));
  });
  it('vote shape: own doc only, known options, no repeats, one unless multiple or ranked', async () => {
    await seed('v1', {});
    await seed('v2', { multiple: true });
    await seed('v3', { ranked: true });
    const bob = as('bob').firestore();
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/v1/votes/alice'), ballot(['o0'])));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/v1/votes/bob'), ballot(['o0', 'o1'])));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/v1/votes/bob'), ballot(['nope'])));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/v2/votes/bob'), ballot(['o0', 'o0'])));
    await assertSucceeds(setDoc(doc(bob, 'chats/c1/messages/v2/votes/bob'), ballot(['o0', 'o1'])));
    await assertSucceeds(setDoc(doc(bob, 'chats/c1/messages/v3/votes/bob'), ballot(['o2', 'o0', 'o1'])));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/v3/votes/bob'), ballot(['o2', 'o0', 'o1', 'o1'])));
    // Taking a vote back is allowed while open.
    await assertSucceeds(deleteDoc(doc(bob, 'chats/c1/messages/v3/votes/bob')));
    await assertFails(setDoc(doc(as('eve').firestore(), 'chats/c1/messages/v1/votes/eve'), ballot(['o0'])));
  });

  describe('scheduled polls', () => {
    const scheduled = (extra: Record<string, unknown> = {}, poll: Record<string, unknown> = {}) => ({
      senderId: 'alice', type: 'poll', sendAt: inHours(3), createdAt: serverTimestamp(),
      poll: { question: 'Later?', multiple: false, options, ...poll }, ...extra,
    });
    it('the sender schedules, lists and cancels their own; others cannot see them', async () => {
      const alice = as('alice').firestore();
      await assertSucceeds(setDoc(doc(alice, 'chats/c1/scheduled/s1'), scheduled()));
      await assertSucceeds(getDocs(query(collection(alice, 'chats/c1/scheduled'), where('senderId', '==', 'alice'))));
      await assertFails(getDoc(doc(as('bob').firestore(), 'chats/c1/scheduled/s1')));
      await assertFails(deleteDoc(doc(as('bob').firestore(), 'chats/c1/scheduled/s1')));
      await assertFails(updateDoc(doc(alice, 'chats/c1/scheduled/s1'), { sendAt: inHours(4) }));
      await assertSucceeds(deleteDoc(doc(alice, 'chats/c1/scheduled/s1')));
    });
    it('needs a future time within 30 days, a valid poll, the right sender and membership', async () => {
      const alice = as('alice').firestore();
      await assertFails(setDoc(doc(alice, 'chats/c1/scheduled/s2'), scheduled({ sendAt: Timestamp.fromMillis(Date.now() - 1000) })));
      await assertFails(setDoc(doc(alice, 'chats/c1/scheduled/s3'), scheduled({ sendAt: inHours(24 * 31) })));
      await assertFails(setDoc(doc(alice, 'chats/c1/scheduled/s4'), scheduled({ senderId: 'bob' })));
      await assertFails(setDoc(doc(alice, 'chats/c1/scheduled/s5'), scheduled({}, { closesAt: inHours(1) }))); // closes before it opens
      await assertSucceeds(setDoc(doc(alice, 'chats/c1/scheduled/s6'), scheduled({}, { closesAt: inHours(5) })));
      await assertFails(setDoc(doc(as('eve').firestore(), 'chats/c1/scheduled/s7'), scheduled({ senderId: 'eve' })));
      // Admin-only group: a plain member cannot schedule.
      await assertFails(setDoc(doc(as('bob').firestore(), 'chats/g1/scheduled/s8'), scheduled({ senderId: 'bob' })));
      await assertSucceeds(setDoc(doc(alice, 'chats/g1/scheduled/s9'), scheduled()));
    });
  });
});

// ─── GIFs ────────────────────────────────────────────────────────────────────
describe('gif messages', () => {
  const gif = (extra: Record<string, unknown> = {}) => newMessage('bob', {
    type: 'gif', text: null,
    gif: {
      url: 'https://media.tenor.com/abc/loop.mp4', previewUrl: 'https://media.tenor.com/abc/preview.gif',
      w: 320, h: 240, provider: 'tenor', id: '123', ...extra,
    },
  });
  it('accepts a Tenor gif and refuses other hosts, plain http and extra keys', async () => {
    const bob = as('bob').firestore();
    await assertSucceeds(setDoc(doc(bob, 'chats/c1/messages/g1'), gif()));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/g2'), gif({ url: 'https://evil.example.com/x.mp4' })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/g3'), gif({ url: 'http://media.tenor.com/x.mp4' })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/g4'), gif({ url: 'https://media.tenor.com.evil.com/x.mp4' })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/g5'), gif({ previewUrl: 'https://evil.example.com/p.gif' })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/g6'), gif({ extra: 1 })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/g7'), gif({ provider: 'other' })));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/g8'), gif({ w: 0 })));
  });
  it('a gif object on a text message is refused', async () => {
    await assertFails(setDoc(doc(as('bob').firestore(), 'chats/c1/messages/g9'), newMessage('bob', { gif: gif().gif })));
  });
  it('the sender can delete it for everyone', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'chats/c1/messages/g10'), { senderId: 'bob', type: 'gif', createdAt: Timestamp.now(), deliveredTo: {}, readBy: {}, reactions: {}, gif: {} });
    });
    await assertSucceeds(updateDoc(doc(as('bob').firestore(), 'chats/c1/messages/g10'), { deletedForEveryone: true, deletedAt: serverTimestamp(), text: null, media: null, gif: deleteField() }));
  });
});

// ─── Disappearing messages ───────────────────────────────────────────────────
describe('disappearing messages', () => {
  it('members cannot set expiresAt, the timer, or the tally themselves', async () => {
    const bob = as('bob').firestore();
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/e1'), newMessage('bob', { expiresAt: Timestamp.fromMillis(Date.now() + 1000) })));
    await assertFails(updateDoc(doc(bob, 'chats/c1/messages/m1'), { expiresAt: Timestamp.fromMillis(0) }));
    await assertFails(updateDoc(doc(bob, 'chats/c1'), { disappearAfterSec: 3600 }));
  });
});

describe('security and scam protection', () => {
  it('only the owner reads security state and the security log; nobody writes them', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await setDoc(doc(ctx.firestore(), 'users/alice/security/state'), { twoStepEnabled: true });
      await setDoc(doc(ctx.firestore(), 'users/alice/securityEvents/e1'), { type: 'newSignIn', alert: true });
      await setDoc(doc(ctx.firestore(), 'twoStepPins/alice'), { hash: 'x', salt: 'y' });
      await setDoc(doc(ctx.firestore(), 'users/alice/phoneContacts/bob'), { at: Timestamp.now() });
    });
    const alice = as('alice').firestore();
    const eve = as('eve').firestore();
    await assertSucceeds(getDoc(doc(alice, 'users/alice/security/state')));
    await assertSucceeds(getDoc(doc(alice, 'users/alice/securityEvents/e1')));
    await assertFails(getDoc(doc(eve, 'users/alice/security/state')));
    await assertFails(getDoc(doc(eve, 'users/alice/securityEvents/e1')));
    await assertFails(setDoc(doc(alice, 'users/alice/security/state'), { twoStepEnabled: false }));
    await assertFails(updateDoc(doc(alice, 'users/alice/securityEvents/e1'), { resolved: true }));
    // The PIN hash and the phone-book flags are server-only.
    await assertFails(getDoc(doc(alice, 'twoStepPins/alice')));
    await assertFails(setDoc(doc(alice, 'twoStepPins/alice'), { hash: 'mine', salt: 'z' }));
    await assertFails(getDoc(doc(alice, 'users/alice/phoneContacts/bob')));
    await assertFails(setDoc(doc(alice, 'users/bob/phoneContacts/alice'), { at: serverTimestamp() }));
    await assertFails(setDoc(doc(alice, 'verificationRequests/alice'), { status: 'approved' }));
  });
  it('private/twoStep style documents cannot replace the server PIN', async () => {
    const alice = as('alice').firestore();
    await assertFails(setDoc(doc(alice, 'accountRecovery/alice'), { email: 'a@b.co', verified: true }));
  });
  it('an account cannot mark itself verified or flagged, or its messages suspected', async () => {
    const bob = as('bob').firestore();
    await assertFails(updateDoc(doc(bob, 'users/bob'), { verifiedBusiness: true, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(bob, 'users/bob'), { flags: { massMessaging: false }, updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(bob, 'chats/c1/messages/m9'), newMessage('bob', { suspected: true })));
    await assertSucceeds(setDoc(doc(bob, 'chats/c1/messages/m9'), newMessage('bob')));
  });
  it('a message cannot be flagged suspected by a member later either', async () => {
    await assertFails(updateDoc(doc(as('bob').firestore(), 'chats/c1/messages/m1'), { suspected: true }));
    await assertFails(updateDoc(doc(as('alice').firestore(), 'chats/c1/messages/m1'), { suspected: false }));
  });
  it('scam is a report reason', async () => {
    const alice = as('alice').firestore();
    const report = (reason: string) => ({ reporterId: 'alice', reportedId: 'eve', reason, status: 'open', createdAt: serverTimestamp() });
    await assertSucceeds(setDoc(doc(alice, 'reports/r1'), report('scam')));
    await assertFails(setDoc(doc(alice, 'reports/r2'), report('made-up')));
  });
  it('the privacy centre flag privacyPublic.messages can be set by its owner only', async () => {
    const alice = as('alice').firestore();
    await assertSucceeds(updateDoc(doc(alice, 'users/alice'), { privacyPublic: { messages: 'Contacts' }, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(as('eve').firestore(), 'users/alice'), { privacyPublic: { messages: 'Everyone' }, updatedAt: serverTimestamp() }));
  });
});
