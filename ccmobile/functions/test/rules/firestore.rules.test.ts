import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterAll, beforeAll, beforeEach, describe, it } from 'vitest';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
  type RulesTestEnvironment,
} from '@firebase/rules-unit-testing';
import { Timestamp, deleteField, doc, getDoc, serverTimestamp, setDoc, updateDoc, getDocs, collection, query, where } from 'firebase/firestore';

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
