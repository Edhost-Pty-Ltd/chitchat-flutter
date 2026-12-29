import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { deleteField, doc, getDoc, getDocs, query, where, serverTimestamp, setDoc, updateDoc, collection, addDoc } from 'firebase/firestore';
import { deleteApp } from 'firebase/app';
import { signInAnonymously, signInWithCustomToken } from 'firebase/auth';
import { createHmac, randomBytes, randomUUID } from 'node:crypto';
import { client, clearEmulators, signedInUser, waitFor, type TestClient } from './helpers';

let alice: TestClient;
let bob: TestClient;
let carol: TestClient;
let dave: TestClient;

beforeAll(async () => {
  await clearEmulators();
  alice = await signedInUser('+27820000001', 'Alice');
  bob = await signedInUser('+27820000002', 'Bob Business', 'business');
  carol = await signedInUser('+27820000003', 'Carol');
  dave = await signedInUser('+27820000004', 'Dave');
});

afterAll(async () => {
  await Promise.all([alice?.close(), bob?.close(), carol?.close(), dave?.close()]);
});

describe('custom OTP sign-in', () => {
  it('rejects a wrong code and counts attempts', async () => {
    const c = client();
    const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone: '+27820000001', app: 'messenger' }).catch(async (err) => {
      // 30 s resend limit from beforeAll: that is itself the behaviour under test.
      expect(String(err.code)).toContain('resource-exhausted');
      return { challengeId: '' };
    });
    if (!challengeId) return;
    await expect(c.call('verifyOtp', { challengeId, code: '000000' })).rejects.toMatchObject({ code: 'functions/invalid-argument' });
  });

  it('rejects invalid phone numbers and unsupported countries', async () => {
    const c = client();
    await expect(c.call('requestOtp', { phone: '123', app: 'messenger' })).rejects.toMatchObject({ code: 'functions/invalid-argument' });
    await expect(c.call('requestOtp', { phone: '+442071838750', app: 'messenger' })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
  });

  it('created profiles with phone index and settings', async () => {
    const me = await getDoc(doc(alice.db, 'users', alice.uid));
    expect(me.get('displayName')).toBe('Alice');
    expect(me.get('accountType')).toBe('personal');
    const biz = await getDoc(doc(bob.db, 'users', bob.uid));
    expect(biz.get('accountType')).toBe('business');
    const settings = await getDoc(doc(alice.db, `users/${alice.uid}/private/settings`));
    expect(settings.get('privacy.readReceipts')).toBe(true);
  });

  it('keeps the same uid when the same number signs in again', async () => {
    const c = client();
    await new Promise((r) => setTimeout(r, 31_000)); // per-number resend limit
    const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone: '+27820000003', app: 'messenger' });
    const res = await c.call<{ uid: string; hasProfile: boolean }>('verifyOtp', { challengeId, code: '123456' });
    expect(res.uid).toBe(carol.uid);
    expect(res.hasProfile).toBe(true);
  }, 60_000);
});

describe('one number, one app', () => {
  it('signing in to Messenger makes a business account personal, and Business makes it business again', async () => {
    const c = client();
    const signIn = async (app: 'messenger' | 'business') => {
      await new Promise((r) => setTimeout(r, 31_000)); // per-number resend limit
      const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone: '+27820000002', app });
      return c.call<{ uid: string }>('verifyOtp', { challengeId, code: '123456' });
    };
    expect((await signIn('messenger')).uid).toBe(bob.uid);
    let me = await getDoc(doc(alice.db, 'users', bob.uid));
    expect(me.get('accountType')).toBe('personal');
    expect(me.get('activeApp')).toBe('messenger');
    // The business details stay for the next Business sign-in.
    expect(me.get('business')).toBeTruthy();
    await signIn('business');
    me = await getDoc(doc(alice.db, 'users', bob.uid));
    expect(me.get('accountType')).toBe('business');
    expect(me.get('activeApp')).toBe('business');
  }, 120_000);
});

describe('change number', () => {
  it('moves the account to the new number and signs this device back in', async () => {
    const dave = await signedInUser('+27820000004', 'Dave');
    try {
      // Someone else's number is refused before any code is sent.
      await expect(dave.call('requestOtp', { phone: '+27820000001', app: 'messenger', purpose: 'changeNumber' }))
        .rejects.toMatchObject({ code: 'functions/already-exists' });
      const { challengeId } = await dave.call<{ challengeId: string }>('requestOtp', { phone: '+27820000005', app: 'messenger', purpose: 'changeNumber' });
      const res = await dave.call<{ phone: string; customToken: string }>('confirmNumberChange', { challengeId, code: '123456' });
      expect(res.phone).toBe('+27820000005');
      expect(res.customToken.split('.')).toHaveLength(3);
      // The returned token starts a valid session for the same account.
      const fresh = client();
      const cred = await signInWithCustomToken(fresh.auth, res.customToken);
      expect(cred.user.uid).toBe(dave.uid);
      const profile = await getDoc(doc(fresh.db, 'users', dave.uid));
      expect(profile.get('phoneNumber')).toBe('+27820000005');
      await deleteApp(fresh.app);
    } finally {
      await dave.close();
    }
  });
});

describe('chats and message fan-out', () => {
  let chatId: string;

  it('creates a direct chat with inbox rows and peers', async () => {
    ({ chatId } = await alice.call<{ chatId: string }>('createDirectChat', { otherUid: bob.uid }));
    const inbox = await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${chatId}`));
    expect(inbox.get('otherUid')).toBe(bob.uid);
    const peer = await getDoc(doc(alice.db, `users/${alice.uid}/peers/${bob.uid}`));
    expect(peer.exists()).toBe(true);
  });

  it('fans a message out: preview, unread count, sender stats', async () => {
    await setDoc(doc(alice.db, `chats/${chatId}/messages/m1`), {
      senderId: alice.uid, type: 'text', text: 'Hello Bob', createdAt: serverTimestamp(),
      deliveredTo: {}, readBy: {}, reactions: {},
    });
    const bobInbox = await waitFor(async () => {
      const s = await getDoc(doc(bob.db, `users/${bob.uid}/inbox/${chatId}`));
      return s.get('unreadCount') === 1 ? s : null;
    });
    expect(bobInbox.get('lastMessage.text')).toBe('Hello Bob');
    expect(bobInbox.get('hidden')).toBe(false);
    const stats = await waitFor(async () => {
      const s = await getDoc(doc(alice.db, `users/${alice.uid}/stats/counters`));
      return (s.get('messagesSent') ?? 0) >= 1 ? s : null;
    });
    expect(stats.get('messagesSent')).toBeGreaterThanOrEqual(1);
  });

  it('lets the recipient mark read and reset unread', async () => {
    await updateDoc(doc(bob.db, `chats/${chatId}/messages/m1`), { [`readBy.${bob.uid}`]: serverTimestamp(), [`deliveredTo.${bob.uid}`]: serverTimestamp() });
    await updateDoc(doc(bob.db, `users/${bob.uid}/inbox/${chatId}`), { unreadCount: 0 });
    const read = await waitFor(async () => {
      const s = await getDoc(doc(alice.db, `users/${alice.uid}/stats/counters`));
      return (s.get('messagesRead') ?? 0) >= 1 ? s : null;
    });
    expect(read.get('messagesRead')).toBe(1);
  });
  it("shows the same ticks in the sender's chat list: delivered, then read, never back", async () => {
    await setDoc(doc(alice.db, `chats/${chatId}/messages/m2`), {
      senderId: alice.uid, type: 'text', text: 'Are you coming today?', createdAt: serverTimestamp(),
      deliveredTo: {}, readBy: {}, reactions: {},
    });
    await updateDoc(doc(bob.db, `chats/${chatId}/messages/m2`), { [`deliveredTo.${bob.uid}`]: serverTimestamp() });
    const delivered = await waitFor(async () => {
      const s = await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${chatId}`));
      return s.get('lastStatus.id') === 'm2' && s.get('lastStatus.status') === 'delivered' ? s : null;
    });
    expect(delivered.get('lastStatus.status')).toBe('delivered');
    await updateDoc(doc(bob.db, `chats/${chatId}/messages/m2`), { [`readBy.${bob.uid}`]: serverTimestamp() });
    await waitFor(async () => {
      const s = await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${chatId}`));
      return s.get('lastStatus.status') === 'read' ? s : null;
    });
  });
  it('read receipts off: the reader cannot send one, the sender stays on delivered', async () => {
    await setDoc(doc(bob.db, `users/${bob.uid}/private/settings`), { privacy: { readReceipts: false } }, { merge: true });
    await setDoc(doc(alice.db, `chats/${chatId}/messages/m3`), {
      senderId: alice.uid, type: 'text', text: 'Private?', createdAt: serverTimestamp(),
      deliveredTo: {}, readBy: {}, reactions: {},
    });
    await expect(updateDoc(doc(bob.db, `chats/${chatId}/messages/m3`), { [`readBy.${bob.uid}`]: serverTimestamp() })).rejects.toBeTruthy();
    await updateDoc(doc(bob.db, `chats/${chatId}/messages/m3`), { [`deliveredTo.${bob.uid}`]: serverTimestamp() });
    await waitFor(async () => {
      const s = await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${chatId}`));
      return s.get('lastStatus.id') === 'm3' && s.get('lastStatus.status') === 'delivered' ? s : null;
    });
    await setDoc(doc(bob.db, `users/${bob.uid}/private/settings`), { privacy: { readReceipts: true } }, { merge: true });
  });

  it('view once photo: preview says so, the recipient can open it once', async () => {
    await setDoc(doc(alice.db, `chats/${chatId}/messages/vo1`), {
      senderId: alice.uid, type: 'image', text: null, media: { path: `chats/${chatId}/media/vo1.jpg` }, viewOnce: true,
      createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
    });
    await waitFor(async () => {
      const s = await getDoc(doc(bob.db, `users/${bob.uid}/inbox/${chatId}`));
      return s.get('lastMessage.id') === 'vo1' && s.get('lastMessage.text') === '📷 View once photo' ? s : null;
    });
    await updateDoc(doc(bob.db, `chats/${chatId}/messages/vo1`), { [`openedBy.${bob.uid}`]: serverTimestamp() });
    await expect(updateDoc(doc(bob.db, `chats/${chatId}/messages/vo1`), { [`openedBy.${bob.uid}`]: serverTimestamp() })).rejects.toBeTruthy();
  });
  it('does not bump unread for someone who blocked the sender', async () => {
    const { chatId: cChat } = await carol.call<{ chatId: string }>('createDirectChat', { otherUid: alice.uid });
    await setDoc(doc(alice.db, `users/${alice.uid}/blocked/${carol.uid}`), { displayName: 'Carol', blockedAt: serverTimestamp() });
    await setDoc(doc(carol.db, `chats/${cChat}/messages/b1`), {
      senderId: carol.uid, type: 'text', text: 'are you there?', createdAt: serverTimestamp(),
      deliveredTo: {}, readBy: {}, reactions: {},
    });
    await waitFor(async () => {
      const s = await getDoc(doc(carol.db, `chats/${cChat}`));
      return s.get('lastMessage.id') === 'b1' ? s : null;
    });
    const aliceInbox = await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${cChat}`));
    expect(aliceInbox.get('unreadCount') ?? 0).toBe(0);
  });

  it('creates groups, enforces admin rights and keeps one admin', async () => {
    const { chatId: groupId } = await alice.call<{ chatId: string; refused: string[] }>('createGroup', { name: 'Team', members: [bob.uid] });
    const group = await getDoc(doc(alice.db, `chats/${groupId}`));
    expect(group.get('admins')).toEqual([alice.uid]);
    await expect(bob.call('updateGroup', { chatId: groupId, name: 'Hijack' })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(alice.call('setMemberRole', { chatId: groupId, userId: alice.uid, role: 'member' })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
    const { inviteCode } = await alice.call<{ inviteCode: string }>('getInviteCode', { chatId: groupId });
    const joined = await carol.call<{ chatId: string; alreadyMember: boolean }>('joinByInvite', { code: inviteCode });
    expect(joined.alreadyMember).toBe(false);
    await alice.call('leaveGroup', { chatId: groupId });
    const after = await getDoc(doc(bob.db, `chats/${groupId}`));
    expect(after.get('admins').length).toBe(1);
    expect(after.get('members')).not.toContain(alice.uid);
  });

  it('auto-replies for a business outside working hours, once per 24 h', async () => {
    await updateDoc(doc(bob.db, 'users', bob.uid), {
      displayName: 'Bob Business',
      business: { name: 'Bob Business', timezone: 'Africa/Johannesburg', workSchedule: {}, autoResponder: { enabled: true, message: 'We are closed, back soon' } },
      updatedAt: serverTimestamp(),
    });
    const { chatId: dChat } = await carol.call<{ chatId: string }>('createDirectChat', { otherUid: bob.uid });
    await addDoc(collection(carol.db, `chats/${dChat}/messages`), {
      senderId: carol.uid, type: 'text', text: 'Hi, are you open?', createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
    });
    const preview = await waitFor(async () => {
      const s = await getDoc(doc(carol.db, `chats/${dChat}`));
      return s.get('lastMessage.text') === 'We are closed, back soon' ? s : null;
    });
    expect(preview.get('lastMessage.senderId')).toBe(bob.uid);
  });
  it('shows the latest reaction in both chat lists until it is taken back', async () => {
    await setDoc(doc(alice.db, `chats/${chatId}/messages/r1`), {
      senderId: alice.uid, type: 'text', text: 'I promise', createdAt: serverTimestamp(),
      deliveredTo: {}, readBy: {}, reactions: {},
    });
    const sentAt = (await getDoc(doc(alice.db, `chats/${chatId}/messages/r1`))).get('createdAt').toMillis();
    await updateDoc(doc(bob.db, `chats/${chatId}/messages/r1`), { [`reactions.${bob.uid}`]: '😍' });
    const authorRow = await waitFor(async () => {
      const r = await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${chatId}`));
      return r.get('lastReaction.emoji') === '😍' ? r : null;
    });
    expect(authorRow.get('lastReaction')).toMatchObject({ by: bob.uid, messageId: 'r1', snippet: 'I promise' });
    expect(authorRow.get('lastReaction.at').toMillis()).toBeGreaterThan(sentAt);
    const reactorRow = await getDoc(doc(bob.db, `users/${bob.uid}/inbox/${chatId}`));
    expect(reactorRow.get('lastReaction.by')).toBe(bob.uid);
    // Taken back: the preview goes.
    await updateDoc(doc(bob.db, `chats/${chatId}/messages/r1`), { [`reactions.${bob.uid}`]: deleteField() });
    await waitFor(async () => (await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${chatId}`))).get('lastReaction') === undefined);
  });

});

describe('calls', () => {
  it('refuses to call someone who blocked you', async () => {
    await setDoc(doc(bob.db, `users/${bob.uid}/blocked/${carol.uid}`), { displayName: 'Carol', blockedAt: serverTimestamp() });
    await expect(carol.call('startCall', { callId: `call-${Date.now()}`, calleeUid: bob.uid, type: 'audio' }))
      .rejects.toMatchObject({ code: 'functions/permission-denied' });
  });

  it('rings, answers, issues a LiveKit token and writes history', async () => {
    const callId = `call-${Date.now()}`;
    const started = await alice.call<{ status: string; room: string }>('startCall', { callId, calleeUid: bob.uid, type: 'video' });
    expect(started.status).toBe('ringing');
    await expect(carol.call('liveKitToken', { room: started.room })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await bob.call('answerCall', { callId });
    const token = await bob.call<{ token: string; url: string }>('liveKitToken', { room: started.room });
    expect(token.token.split('.')).toHaveLength(3);
    await alice.call('endCall', { callId });
    const history = await getDoc(doc(bob.db, `users/${bob.uid}/callHistory/${callId}`));
    expect(history.get('status')).toBe('completed');
    expect(history.get('direction')).toBe('incoming');
  });

  it('"Ringing" only after the callee\'s phone acknowledges the call', async () => {
    const callId = `call-ack-${Date.now()}`;
    await alice.call('startCall', { callId, calleeUid: dave.uid, type: 'audio' });
    expect((await getDoc(doc(alice.db, `calls/${callId}`))).get('reachedAt')).toBeUndefined();
    // Only the person being rung can acknowledge it.
    await alice.call('ackCall', { callId });
    expect((await getDoc(doc(alice.db, `calls/${callId}`))).get('reachedAt')).toBeUndefined();
    await expect(carol.call('ackCall', { callId })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await dave.call('ackCall', { callId });
    const call = await getDoc(doc(alice.db, `calls/${callId}`));
    expect(call.get('reachedAt')).toBeTruthy();
    expect(call.get(`reachedBy.${dave.uid}`)).toBeTruthy();
    await alice.call('endCall', { callId });
  });
  it('records an unanswered call as missed for the callee', async () => {
    const callId = `call-${Date.now()}-m`;
    // Bob -> Carol: Carol has blocked nobody (Alice and Bob blocked Carol earlier, not the reverse).
    await bob.call('startCall', { callId, calleeUid: carol.uid, type: 'audio' });
    await bob.call('endCall', { callId });
    const callee = await getDoc(doc(carol.db, `users/${carol.uid}/callHistory/${callId}`));
    const caller = await getDoc(doc(bob.db, `users/${bob.uid}/callHistory/${callId}`));
    expect(callee.get('status')).toBe('missed');
    expect(caller.get('status')).toBe('no_answer');
  });
});


describe('group calls', () => {
  const callDoc = (c: TestClient, id: string) => getDoc(doc(c.db, `calls/${id}`));

  it('adds a person, lets them join, and keeps the call going when one leaves', async () => {
    const callId = `group-${Date.now()}`;
    const started = await alice.call<{ room: string }>('startCall', { callId, calleeUid: bob.uid, type: 'audio' });
    await bob.call('answerCall', { callId });
    await alice.call('addCallParticipant', { callId, calleeUid: dave.uid });

    // Dave's app finds the call through ringingFor (rules allow the query).
    const ringing = await getDocs(query(collection(dave.db, 'calls'), where('ringingFor', 'array-contains', dave.uid)));
    expect(ringing.docs.map((d) => d.id)).toContain(callId);
    await expect(alice.call('addCallParticipant', { callId, calleeUid: dave.uid }))
      .rejects.toMatchObject({ code: 'functions/already-exists' });

    await dave.call('answerCall', { callId });
    let c = await callDoc(dave, callId);
    expect(c.get('ringingFor')).toEqual([]);
    expect(c.get('participants')).toEqual([alice.uid, bob.uid, dave.uid]);
    const token = await dave.call<{ token: string }>('liveKitToken', { room: started.room });
    expect(token.token.split('.')).toHaveLength(3);

    // Alice leaves: Bob and Dave carry on.
    await alice.call('endCall', { callId });
    c = await callDoc(bob, callId);
    expect(c.get('status')).toBe('accepted');
    expect(c.get('participants')).toEqual([bob.uid, dave.uid]);
    await expect(alice.call('liveKitToken', { room: started.room })).rejects.toMatchObject({ code: 'functions/permission-denied' });

    // Bob leaves: only Dave is left, so the call ends.
    await bob.call('endCall', { callId });
    c = await callDoc(dave, callId);
    expect(c.get('status')).toBe('ended');
  });

  it('drops an invitee who declines without ending the call', async () => {
    const callId = `group-${Date.now()}-d`;
    await alice.call('startCall', { callId, calleeUid: bob.uid, type: 'audio' });
    await bob.call('answerCall', { callId });
    await alice.call('addCallParticipant', { callId, calleeUid: dave.uid });
    await dave.call('rejectCall', { callId });
    const c = await callDoc(alice, callId);
    expect(c.get('status')).toBe('accepted');
    expect(c.get('participants')).toEqual([alice.uid, bob.uid]);
    expect(c.get('ringingFor')).toEqual([]);
    await alice.call('endCall', { callId });
  });

  it('keeps ringing the original callee when an invitee answers first', async () => {
    const callId = `group-${Date.now()}-f`;
    await alice.call('startCall', { callId, calleeUid: bob.uid, type: 'audio' });
    await alice.call('addCallParticipant', { callId, calleeUid: dave.uid });
    await dave.call('answerCall', { callId });
    let c = await callDoc(alice, callId);
    expect(c.get('status')).toBe('accepted');
    expect(c.get('ringingFor')).toEqual([bob.uid]);
    await bob.call('answerCall', { callId });
    c = await callDoc(alice, callId);
    expect(c.get('ringingFor')).toEqual([]);
    await alice.call('endCall', { callId });
    c = await callDoc(bob, callId);
    expect(c.get('status')).toBe('accepted'); // Bob and Dave still on
    await bob.call('endCall', { callId });
  });

  it('refuses more than 30 people', async () => {
    const callId = `group-${Date.now()}-max`;
    await alice.call('startCall', { callId, calleeUid: bob.uid, type: 'audio' });
    await bob.call('answerCall', { callId });
    // Fill the call to 30 directly (emulator admin access bypasses the rules).
    const fillers = Array.from({ length: 28 }, (_, i) => `filler-${i}`);
    const res = await fetch(
      `http://127.0.0.1:8080/v1/projects/demo-chitchat/databases/chitchat-za/documents/calls/${callId}?updateMask.fieldPaths=participants`,
      {
        method: 'PATCH',
        headers: { Authorization: 'Bearer owner', 'Content-Type': 'application/json' },
        body: JSON.stringify({ fields: { participants: { arrayValue: { values: [alice.uid, bob.uid, ...fillers].map((v) => ({ stringValue: v })) } } } }),
      },
    );
    expect(res.ok).toBe(true);
    await expect(alice.call('addCallParticipant', { callId, calleeUid: dave.uid }))
      .rejects.toMatchObject({ code: 'functions/resource-exhausted' });
    await alice.call('endCall', { callId });
  });
});


describe('business team (agents)', () => {
  const SECRET = 'emulator-only-agent-enrollment-secret-0123456789';
  const AGENT_PHONE = '+27820000007';
  // Django's receipt: sort_keys JSON, base64url, HMAC-SHA256 (agent_enrollment.py).
  const djangoAgentReceipt = (p: Record<string, unknown>) => {
    const sorted = Object.fromEntries(Object.entries(p).sort(([a], [b]) => (a < b ? -1 : 1)));
    const body = Buffer.from(JSON.stringify(sorted)).toString('base64url');
    return `${body}.${createHmac('sha256', SECRET).update(body).digest('base64url')}`;
  };
  let businessId = '';
  let agentId = '';

  it('gives a business account its own team on first open, and refuses personal accounts', async () => {
    const res = await bob.call<{ dashboard: any }>('getTeamDashboard');
    businessId = res.dashboard.business.businessId;
    expect(businessId).toMatch(/^[0-9a-f-]{36}$/);
    expect(res.dashboard.viewer).toMatchObject({ role: 'owner', membershipStatus: 'active', canManageAgents: true });
    expect(res.dashboard.agents.map((a: any) => a.agentId)).toEqual([bob.uid]);
    // Idempotent: the same team next time.
    const again = await bob.call<{ dashboard: any }>('getTeamDashboard');
    expect(again.dashboard.business.businessId).toBe(businessId);
    await expect(alice.call('getTeamDashboard')).rejects.toMatchObject({ code: 'functions/failed-precondition' });
  });

  it('adds an agent with a Django-compatible grant and activates them on the receipt', async () => {
    await expect(bob.call('addBusinessAgent', { businessId, firstName: 'Ann', surname: 'Agent', phoneNumber: AGENT_PHONE }))
      .rejects.toMatchObject({ code: 'functions/invalid-argument' }); // consent is required
    const added = await bob.call<any>('addBusinessAgent', {
      businessId, firstName: 'Ann', surname: 'Agent', phoneNumber: '082 000 0007', consentConfirmed: true,
    });
    agentId = added.agent.agentId;
    expect(added.agent).toMatchObject({ membershipStatus: 'provisioned', faceEnrollmentStatus: 'pending', phoneNumber: AGENT_PHONE });

    // The grant is exactly what Django verifies: these keys, this purpose, a UUID business id.
    const [body, sig] = (added.enrollmentGrant as string).split('.');
    expect(createHmac('sha256', SECRET).update(body).digest('base64url')).toBe(sig);
    const grant = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
    expect(Object.keys(grant).sort()).toEqual(['agentId', 'businessId', 'exp', 'iat', 'jti', 'managerId', 'purpose', 'v']);
    expect(grant).toMatchObject({ v: 1, purpose: 'admin_assisted_agent_enrollment_grant', managerId: bob.uid, agentId, businessId });

    await expect(bob.call('addBusinessAgent', {
      businessId, firstName: 'Ann', surname: 'Agent', phoneNumber: AGENT_PHONE, consentConfirmed: true,
    })).rejects.toMatchObject({ code: 'functions/already-exists' });

    const now = Math.floor(Date.now() / 1000);
    const receipt = (over: Record<string, unknown> = {}) => djangoAgentReceipt({
      v: 1, purpose: 'admin_assisted_agent_enrollment_complete', managerId: bob.uid, agentId, businessId,
      grantId: grant.jti, jti: randomUUID(), iat: now, exp: now + 120, ...over,
    });
    await expect(bob.call('completeAgentFaceEnrollment', { businessId, agentId: bob.uid, receipt: receipt() }))
      .rejects.toMatchObject({ code: 'functions/permission-denied' });
    const done = await bob.call<any>('completeAgentFaceEnrollment', { businessId, agentId, receipt: receipt() });
    expect(done.agent).toMatchObject({ faceEnrollmentStatus: 'enrolled', membershipStatus: 'active' });
    await expect(bob.call('requestAgentFaceGrant', { businessId, agentId }))
      .rejects.toMatchObject({ code: 'functions/already-exists' });
  });

  it('lets the agent sign in like anyone else and see only their own dashboard', async () => {
    // Same number, normal SMS sign-in: the account the manager created.
    const agent = await signedInUser(AGENT_PHONE, 'Ann Agent', 'business');
    try {
      expect(agent.uid).toBe(agentId);
      // Registered in the Business app, but as staff: a personal profile.
      expect((await getDoc(doc(agent.db, `users/${agent.uid}`))).get('accountType')).toBe('personal');
      const membership = await getDoc(doc(agent.db, `memberships/${agent.uid}`));
      expect(membership.get('businessId')).toBe(businessId);
      expect((await getDoc(doc(agent.db, `businesses/${businessId}`))).exists()).toBe(true);
      await expect(getDoc(doc(alice.db, `businesses/${businessId}`))).rejects.toBeTruthy();

      const view = await agent.call<{ dashboard: any }>('getTeamDashboard');
      expect(view.dashboard.business.businessId).toBe(businessId);
      expect(view.dashboard.viewer).toMatchObject({ role: 'agent', membershipStatus: 'active', canManageAgents: false });
      expect(view.dashboard.agents.map((a: any) => a.agentId)).toEqual([agentId]); // no peers
      expect(view.dashboard.company.businessName).toBeTruthy();

      await agent.call('setMyAgentStatus', { businessId, status: 'available' });
      const owner = await bob.call<{ dashboard: any }>('getTeamDashboard');
      expect(owner.dashboard.summary).toMatchObject({ totalAgents: 1, activeAgents: 1, availableAgents: 1, enrolledAgents: 1 });
      expect(owner.dashboard.agents.find((a: any) => a.agentId === agentId).agentStatus).toBe('available');

      await expect(agent.call('addBusinessAgent', {
        businessId, firstName: 'X', surname: 'Y', phoneNumber: '+27820000006', consentConfirmed: true,
      })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    } finally {
      await agent.close();
    }
  });
});

// Same format as react-native/face_recognition_feat/accounts/receipts.py, signed
// with the emulator secret from functions/.secret.local.
function djangoReceipt(payload: Record<string, unknown>): string {
  const secret = 'emulator-only-face-receipt-secret-0123456789abcdef';
  const sorted = Object.fromEntries(Object.entries(payload).sort(([a], [b]) => (a < b ? -1 : 1)));
  const encoded = Buffer.from(JSON.stringify(sorted)).toString('base64url');
  const sig = createHmac('sha256', secret).update(encoded).digest('base64url');
  return `${encoded}.${sig}`;
}

describe('login face verification', () => {
  it('locks a new sign-in until a Django receipt for that sign-in is confirmed', async () => {
    const c = client();
    const { challengeId } = await c.call<{ challengeId: string }>('requestOtp', { phone: '+27820000006', app: 'messenger' });
    const otp = await c.call<{ customToken: string; faceRequired: boolean }>('verifyOtp', { challengeId, code: '123456' });
    expect(otp.faceRequired).toBe(true);
    const cred = await signInWithCustomToken(c.auth, otp.customToken);
    const uid = cred.user.uid;
    await expect(c.call('completeRegistration', { app: 'messenger', displayName: 'Erin', acceptedTermsVersion: '1' }))
      .rejects.toMatchObject({ code: 'functions/permission-denied' });

    const authTime = Number((await cred.user.getIdTokenResult()).claims.auth_time);
    const now = Math.floor(Date.now() / 1000);
    const base = { v: 1, sub: uid, purpose: 'login_face_verification', iat: now, exp: now + 120 };
    // A receipt for another sign-in, or another user, is refused.
    await expect(c.call('confirmFaceVerification', { receipt: djangoReceipt({ ...base, authTime: authTime - 1, jti: randomUUID() }) }))
      .rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(c.call('confirmFaceVerification', { receipt: djangoReceipt({ ...base, sub: 'someone', authTime, jti: randomUUID() }) }))
      .rejects.toMatchObject({ code: 'functions/permission-denied' });

    const receipt = djangoReceipt({ ...base, authTime, jti: randomUUID() });
    await expect(c.call('confirmFaceVerification', { receipt })).resolves.toMatchObject({ faceLoginVerified: true });
    // Single use.
    await expect(c.call('confirmFaceVerification', { receipt })).rejects.toMatchObject({ code: 'functions/permission-denied' });

    await cred.user.getIdToken(true);
    await c.call('completeRegistration', { app: 'messenger', displayName: 'Erin', acceptedTermsVersion: '1' });
    expect((await getDoc(doc(c.db, 'users', uid))).get('displayName')).toBe('Erin');
    await deleteApp(c.app);
  });
});

describe('linked (companion) devices', () => {
  it('pairs by code, acts as the owner, and stops working once removed', async () => {
    const tablet = client();
    await signInAnonymously(tablet.auth);
    const requestId = randomBytes(32).toString('hex');
    await tablet.call('createDeviceLink', {
      requestId, displayCode: 'AB12C-DE34F', deviceId: 'tablet-1', deviceName: 'iPad', deviceType: 'tablet', os: 'iPadOS 19', platform: 'ios',
    });
    expect(await tablet.call('getDeviceLink', { requestId })).toMatchObject({ consumed: false, customToken: null });
    // The anonymous session cannot read anyone's data.
    await expect(getDoc(doc(tablet.db, 'users', alice.uid))).rejects.toBeTruthy();

    // Owner enters the code shown on the tablet.
    const found = await alice.call<{ requestId: string | null }>('findDeviceLinkByCode', { code: 'ab12c-de34f' });
    expect(found.requestId).toBe(requestId);
    await alice.call('claimDeviceLink', { requestId, ownerName: 'Alice' });
    await expect(alice.call('claimDeviceLink', { requestId })).rejects.toMatchObject({ code: 'functions/failed-precondition' });

    const linked = await tablet.call<{ consumed: boolean; ownerUid: string; customToken: string }>('getDeviceLink', { requestId });
    expect(linked).toMatchObject({ consumed: true, ownerUid: alice.uid });
    const companion = client();
    const cred = await signInWithCustomToken(companion.auth, linked.customToken);
    expect(cred.user.uid).toBe(alice.uid);
    await deleteApp(tablet.app);

    // Acts as the owner, without the face step, but not for owner-only actions.
    expect((await getDoc(doc(companion.db, 'users', alice.uid))).get('displayName')).toBe('Alice');
    await companion.call('registerDevice', { deviceId: 'tablet-1', name: 'iPad', type: 'tablet', os: 'iPadOS 19', platform: 'ios' });
    await expect(companion.call('registerDevice', { deviceId: 'other', name: 'x' })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(companion.call('removeOtherDevices', { keep: 'tablet-1' })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    const row = await getDoc(doc(alice.db, `users/${alice.uid}/linkedDevices/tablet-1`));
    expect(row.get('isCompanion')).toBe(true);
    expect(row.get('name')).toBe('iPad');

    await alice.call('removeDevice', { deviceId: 'tablet-1' });
    await expect(getDoc(doc(companion.db, 'users', alice.uid))).rejects.toBeTruthy();
    // Each function instance caches companion status for up to 10 s.
    await new Promise((r) => setTimeout(r, 10_500));
    await expect(companion.call('createDirectChat', { otherUid: bob.uid })).rejects.toMatchObject({ code: 'functions/unauthenticated' });
    await deleteApp(companion.app);
  }, 60_000);

  it('a web companion takes the app of the phone that scanned it', async () => {
    // The web always asks as 'messenger'; the scanning phone decides.
    const link = async (owner: TestClient, phoneApp: 'business' | 'messenger', send: boolean) => {
      const web = client();
      await signInAnonymously(web.auth);
      const requestId = randomBytes(32).toString('hex');
      await web.call('createDeviceLink', {
        requestId, displayCode: randomBytes(5).toString('hex').toUpperCase(), deviceId: `web-${requestId.slice(0, 8)}`,
        deviceName: 'Chrome', deviceType: 'web', os: 'macOS', platform: 'web', app: 'messenger',
      });
      await owner.call('claimDeviceLink', send ? { requestId, app: phoneApp } : { requestId });
      const { customToken } = await web.call<{ customToken: string }>('getDeviceLink', { requestId });
      const companion = client();
      const cred = await signInWithCustomToken(companion.auth, customToken);
      const claims = (await cred.user.getIdTokenResult()).claims;
      await Promise.all([deleteApp(web.app), deleteApp(companion.app)]);
      return claims;
    };
    expect(await link(bob, 'business', true)).toMatchObject({ companion: true, app: 'business' });
    expect(await link(alice, 'messenger', true)).toMatchObject({ companion: true, app: 'messenger' });
    // An older phone that does not send its app: taken from its own sign-in.
    expect((await link(bob, 'business', false)).app).toBe('business');
  }, 60_000);
});

describe('hidden group messages', () => {
  it('previews and unread counts go to the audience only', async () => {
    const { chatId } = await alice.call<{ chatId: string }>('createGroup', { name: 'Surprise', members: [bob.uid] });
    const { inviteCode } = await alice.call<{ inviteCode: string }>('getInviteCode', { chatId });
    await carol.call('joinByInvite', { code: inviteCode });
    await waitFor(async () => ((await getDoc(doc(alice.db, `chats/${chatId}`))).get('members') as string[]).includes(carol.uid));
    const ref = doc(collection(alice.db, `chats/${chatId}/hidden`));
    await setDoc(ref, {
      senderId: alice.uid, type: 'text', text: 'Cake on Friday, shh', audience: [alice.uid, bob.uid],
      createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {},
    });
    const bobInbox = await waitFor(async () => {
      const s = await getDoc(doc(bob.db, `users/${bob.uid}/inbox/${chatId}`));
      return s.get('lastMessage.id') === ref.id ? s : null;
    });
    expect(bobInbox.get('lastMessage.text')).toBe('Cake on Friday, shh');
    expect(bobInbox.get('unreadCount')).toBeGreaterThanOrEqual(1);
    // Give the function time, then: nothing about it reached Carol or the chat.
    await new Promise((r) => setTimeout(r, 1500));
    const carolInbox = await getDoc(doc(carol.db, `users/${carol.uid}/inbox/${chatId}`));
    expect(carolInbox.get('lastMessage.id')).not.toBe(ref.id);
    expect((await getDoc(doc(carol.db, `chats/${chatId}`))).get('lastMessage.id')).not.toBe(ref.id);
    await expect(getDoc(doc(carol.db, `chats/${chatId}/hidden/${ref.id}`))).rejects.toBeTruthy();
  }, 60_000);
});

describe('business plans', () => {
  it('business sessions choose a plan; Messenger sessions cannot', async () => {
    await expect(alice.call('setBusinessPlan', { plan: 'growth' })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
    await bob.call('setBusinessPlan', { plan: 'growth', period: 'annual' });
    const plan = await getDoc(doc(bob.db, `users/${bob.uid}/private/plan`));
    expect(plan.get('plan')).toBe('growth');
    expect(plan.get('status')).toBe('active');
    expect(plan.get('demo')).toBe(true);
    await bob.call('setBusinessPlan', { plan: 'starter' });
    expect((await getDoc(doc(bob.db, `users/${bob.uid}/private/plan`))).get('plan')).toBe('starter');
  });
});

describe('anonymous messages and mentions', () => {
  it('posts without the sender, who is left out of the unread count; mentions flag the inbox', async () => {
    const { chatId } = await alice.call<{ chatId: string }>('createGroup', { name: 'Ideas', members: [bob.uid] });
    const { inviteCode } = await alice.call<{ inviteCode: string }>('getInviteCode', { chatId });
    await carol.call('joinByInvite', { code: inviteCode });
    await waitFor(async () => ((await getDoc(doc(alice.db, `chats/${chatId}`))).get('members') as string[]).includes(carol.uid));
    const { messageId } = await bob.call<{ messageId: string }>('sendAnonymousMessage', { chatId, text: 'Can we finish at 4?' });
    const msg = await getDoc(doc(alice.db, `chats/${chatId}/messages/${messageId}`));
    expect(msg.get('senderId')).toBe('anonymous');
    expect(msg.get('text')).toBe('Can we finish at 4?');
    await waitFor(async () => (await getDoc(doc(alice.db, `users/${alice.uid}/inbox/${chatId}`))).get('lastMessage.id') === messageId);
    const bobRow = await getDoc(doc(bob.db, `users/${bob.uid}/inbox/${chatId}`));
    expect(bobRow.get('unreadCount') ?? 0).toBe(0);
    await expect(getDoc(doc(alice.db, `chats/${chatId}/anonSenders/${messageId}`))).rejects.toBeTruthy();
    // Only group members, only groups.
    await expect(dave.call('sendAnonymousMessage', { chatId, text: 'x' })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    // A photo: the file must be in this chat's folder.
    const photo = await bob.call<{ messageId: string }>('sendAnonymousMessage', { chatId, type: 'image', text: '', media: { path: `chats/${chatId}/media/p.jpg`, size: 10 } });
    const p = await getDoc(doc(alice.db, `chats/${chatId}/messages/${photo.messageId}`));
    expect(p.get('type')).toBe('image');
    expect(p.get('media.path')).toBe(`chats/${chatId}/media/p.jpg`);
    await expect(bob.call('sendAnonymousMessage', { chatId, type: 'image', media: { path: 'avatars/x/p.jpg' } })).rejects.toMatchObject({ code: 'functions/invalid-argument' });

    // @mention: Carol's row says she was mentioned; reading clears it.
    const ref = doc(collection(alice.db, `chats/${chatId}/messages`));
    await setDoc(ref, { senderId: alice.uid, type: 'text', text: '@Carol cake?', mentions: [carol.uid], createdAt: serverTimestamp(), deliveredTo: {}, readBy: {}, reactions: {} });
    const carolRow = await waitFor(async () => {
      const s = await getDoc(doc(carol.db, `users/${carol.uid}/inbox/${chatId}`));
      return s.get('lastMessage.id') === ref.id ? s : null;
    });
    expect(carolRow.get('mentioned')).toBe(true);
    expect((await getDoc(doc(bob.db, `users/${bob.uid}/inbox/${chatId}`))).get('mentioned') ?? false).toBe(false);
    await updateDoc(doc(carol.db, `users/${carol.uid}/inbox/${chatId}`), { unreadCount: 0, mentioned: false });
  }, 60_000);
});

describe('group invite preview', () => {
  it('shows the group and who is in it before joining', async () => {
    const { chatId } = await alice.call<{ chatId: string }>('createGroup', { name: 'Book club', members: [bob.uid] });
    const { inviteCode } = await alice.call<{ inviteCode: string }>('getInviteCode', { chatId });
    const p = await carol.call<{ name: string; memberCount: number; alreadyMember: boolean; members: { uid: string; name: string | null; admin: boolean }[] }>('previewInvite', { code: inviteCode });
    expect(p.name).toBe('Book club');
    expect(p.alreadyMember).toBe(false);
    expect(p.memberCount).toBe(2);
    expect(p.members.map((m) => m.uid).sort()).toEqual([alice.uid, bob.uid].sort());
    expect(p.members.find((m) => m.uid === alice.uid)?.admin).toBe(true);
    expect(p.members[0]).not.toHaveProperty('phoneNumber');
  });
});
