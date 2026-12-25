// Meetings: instant meetings, the web join flow (guests, access code,
// waiting room), host controls and the meeting chat rules.
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { deleteApp } from 'firebase/app';
import { signInAnonymously, signInWithCustomToken } from 'firebase/auth';
import { addDoc, collection, doc, getDoc, getDocs, serverTimestamp } from 'firebase/firestore';
import { client, clearEmulators, signedInUser, type TestClient } from './helpers';

let olivia: TestClient; // organiser
let ian: TestClient; // invited ChitChat user
let una: TestClient; // ChitChat user who was not invited

type Guest = ReturnType<typeof client> & { uid: string };
async function guest(): Promise<Guest> {
  const c = client();
  const cred = await signInAnonymously(c.auth);
  return Object.assign(c, { uid: cred.user.uid });
}

beforeAll(async () => {
  await clearEmulators();
  olivia = await signedInUser('+27820000101', 'Olivia');
  ian = await signedInUser('+27820000102', 'Ian', 'business');
  una = await signedInUser('+27820000103', 'Una');
});

afterAll(async () => {
  await Promise.all([olivia?.close(), ian?.close(), una?.close()]);
});

async function instantMeeting(guestAccess = true): Promise<{ meetingId: string; accessCode: string }> {
  const { meetingId } = await olivia.call<{ meetingId: string }>('createMeeting', {
    title: 'Client presentation prep', instant: true, durationMinutes: 30, participants: [ian.uid], guestAccess,
  });
  const m = await getDoc(doc(olivia.db, 'meetings', meetingId));
  return { meetingId, accessCode: m.get('accessCode') as string };
}

describe('creating meetings', () => {
  it('creates an instant meeting with an access code, hosts and no reminders', async () => {
    const { meetingId, accessCode } = await instantMeeting();
    const m = await getDoc(doc(olivia.db, 'meetings', meetingId));
    expect(m.get('status')).toBe('scheduled');
    expect(m.get('hosts')).toEqual([olivia.uid]);
    expect(m.get('participants')).toEqual([olivia.uid, ian.uid]);
    expect(m.get('guestAccess')).toBe(true);
    expect(m.get('locked')).toBe(false);
    expect(accessCode).toMatch(/^[2-9A-HJKMNP-TV-Z]{8}$/);
    expect(m.get('nextNoticeAt')).toBeUndefined();
    expect(m.get('endsAt').toMillis() - m.get('startsAt').toMillis()).toBe(30 * 60000);
  });

  it('still requires a time for scheduled meetings and someone to meet', async () => {
    await expect(olivia.call('createMeeting', { title: 'x', participants: [ian.uid] })).rejects.toMatchObject({ code: 'functions/invalid-argument' });
    const now = Date.now();
    await expect(olivia.call('createMeeting', { title: 'x', startsAt: now + 3600_000, endsAt: now + 7200_000 }))
      .rejects.toMatchObject({ code: 'functions/invalid-argument' });
    const { meetingId } = await olivia.call<{ meetingId: string }>('createMeeting', {
      title: 'Scheduled', startsAt: now + 3600_000, endsAt: now + 7200_000, participants: [ian.uid], description: 'Agenda',
    });
    const m = await getDoc(doc(ian.db, 'meetings', meetingId));
    expect(m.get('guestAccess')).toBe(false);
    expect(m.get('description')).toBe('Agenda');
    expect(m.get('nextNoticeAt')).toBeTruthy();
  });

  it('guests and uninvited users cannot read the meeting document', async () => {
    const { meetingId } = await instantMeeting();
    const g = await guest();
    await expect(getDoc(doc(g.db, 'meetings', meetingId))).rejects.toBeTruthy();
    await expect(getDoc(doc(una.db, 'meetings', meetingId))).rejects.toBeTruthy();
    await deleteApp(g.app);
  });
});

describe('joining from the web', () => {
  it('the meeting id alone is never enough', async () => {
    const { meetingId } = await instantMeeting();
    const g = await guest();
    const preview = await g.call<Record<string, unknown>>('getMeetingPreview', { meetingId });
    expect(preview).toMatchObject({ title: 'Client presentation prep', organizerName: 'Olivia', guestAccess: true, invited: false, isHost: false, myState: null });
    expect(preview).not.toHaveProperty('accessCode');
    expect(preview).not.toHaveProperty('participants');
    await expect(g.call('requestMeetingJoin', { meetingId, displayName: 'Gail' })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(g.call('requestMeetingJoin', { meetingId, displayName: 'Gail', accessCode: 'WRONG234' })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(g.call('joinMeetingRoom', { meetingId })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await deleteApp(g.app);
  });

  it('a guest waits, is admitted by the host, gets a token and can chat', async () => {
    const { meetingId, accessCode } = await instantMeeting();
    const g = await guest();
    const lower = accessCode.toLowerCase().replace(/(.{4})/, '$1-');
    expect(await g.call('requestMeetingJoin', { meetingId, displayName: 'Gail', accessCode: lower })).toEqual({ state: 'waiting' });
    // Asking again does not create a second request.
    expect(await g.call('requestMeetingJoin', { meetingId, displayName: 'Gail', accessCode })).toEqual({ state: 'waiting' });
    await expect(g.call('joinMeetingRoom', { meetingId })).rejects.toMatchObject({ code: 'functions/permission-denied' });

    // The guest sees only its own row; it cannot chat yet.
    const mine = await getDoc(doc(g.db, `meetings/${meetingId}/participants/${g.uid}`));
    expect(mine.data()).toMatchObject({ state: 'waiting', kind: 'guest', displayName: 'Gail' });
    await expect(getDocs(collection(g.db, `meetings/${meetingId}/participants`))).rejects.toBeTruthy();
    await expect(addDoc(collection(g.db, `meetings/${meetingId}/messages`), {
      senderId: g.uid, senderName: 'Gail', senderKind: 'guest', text: 'hi', createdAt: serverTimestamp(),
    })).rejects.toBeTruthy();

    // Only hosts decide.
    await expect(ian.call('respondToJoinRequest', { meetingId, participantId: g.uid, admit: true })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    const waiting = await getDocs(collection(olivia.db, `meetings/${meetingId}/participants`));
    expect(waiting.docs.map((d) => d.get('state'))).toContain('waiting');
    await olivia.call('respondToJoinRequest', { meetingId, participantId: g.uid, admit: true });

    const room = await g.call<{ token: string; room: string; role: string }>('joinMeetingRoom', { meetingId });
    expect(room.room).toBe(`meeting_${meetingId}`);
    expect(room.role).toBe('guest');
    expect(room.token.split('.')).toHaveLength(3);
    const status = await getDoc(doc(olivia.db, 'meetings', meetingId));
    expect(status.get('status')).toBe('active');

    await addDoc(collection(g.db, `meetings/${meetingId}/messages`), {
      senderId: g.uid, senderName: 'Gail', senderKind: 'guest', text: 'Hello everyone', createdAt: serverTimestamp(),
    });
    // A spoofed name is refused.
    await expect(addDoc(collection(g.db, `meetings/${meetingId}/messages`), {
      senderId: g.uid, senderName: 'Olivia', senderKind: 'guest', text: 'I am the host', createdAt: serverTimestamp(),
    })).rejects.toBeTruthy();
    // Invitees read the chat too.
    const chat = await getDocs(collection(ian.db, `meetings/${meetingId}/messages`));
    expect(chat.docs.map((d) => d.get('text'))).toEqual(['Hello everyone']);
    await deleteApp(g.app);
  });

  it('invitees join at once; denied and removed people stay out', async () => {
    const { meetingId, accessCode } = await instantMeeting();
    expect(await ian.call('requestMeetingJoin', { meetingId })).toEqual({ state: 'admitted' });
    expect((await ian.call<{ role: string }>('joinMeetingRoom', { meetingId })).role).toBe('participant');

    const denied = await guest();
    await denied.call('requestMeetingJoin', { meetingId, displayName: 'Dan', accessCode });
    await olivia.call('respondToJoinRequest', { meetingId, participantId: denied.uid, admit: false });
    await expect(denied.call('requestMeetingJoin', { meetingId, displayName: 'Dan', accessCode })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(denied.call('joinMeetingRoom', { meetingId })).rejects.toMatchObject({ code: 'functions/permission-denied' });

    // An uninvited ChitChat user uses the waiting room under their own name.
    expect(await una.call('requestMeetingJoin', { meetingId, accessCode, displayName: 'Fake name' })).toEqual({ state: 'waiting' });
    const row = await getDoc(doc(una.db, `meetings/${meetingId}/participants/${una.uid}`));
    expect(row.data()).toMatchObject({ kind: 'user', displayName: 'Una' });

    // Removing an invitee stops both the web and the app token.
    await expect(olivia.call('removeMeetingParticipant', { meetingId, participantId: olivia.uid })).rejects.toBeTruthy();
    await olivia.call('removeMeetingParticipant', { meetingId, participantId: ian.uid });
    await expect(ian.call('joinMeetingRoom', { meetingId })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await expect(ian.call('liveKitToken', { room: `meeting_${meetingId}` })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await deleteApp(denied.app);
  });

  it('locking stops new requests; guest access off stops guests', async () => {
    const { meetingId, accessCode } = await instantMeeting();
    await expect(ian.call('updateMeetingSettings', { meetingId, locked: true })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await olivia.call('updateMeetingSettings', { meetingId, locked: true });
    const g = await guest();
    await expect(g.call('requestMeetingJoin', { meetingId, displayName: 'Lou', accessCode })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
    // Invitees still get in while it is locked.
    expect(await ian.call('requestMeetingJoin', { meetingId })).toEqual({ state: 'admitted' });
    await olivia.call('updateMeetingSettings', { meetingId, locked: false, guestAccess: false });
    await expect(g.call('requestMeetingJoin', { meetingId, displayName: 'Lou', accessCode })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await deleteApp(g.app);
  });

  it('a host chosen by the organiser can admit; ended and cancelled meetings refuse everyone', async () => {
    const { meetingId, accessCode } = await instantMeeting();
    await olivia.call('setMeetingHost', { meetingId, participantId: ian.uid, host: true });
    const g = await guest();
    await g.call('requestMeetingJoin', { meetingId, displayName: 'Hana', accessCode });
    await ian.call('respondToJoinRequest', { meetingId, participantId: g.uid, admit: true });
    await expect(ian.call('endMeeting', { meetingId })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await olivia.call('endMeeting', { meetingId });
    await expect(g.call('joinMeetingRoom', { meetingId })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
    await expect(ian.call('liveKitToken', { room: `meeting_${meetingId}` })).rejects.toMatchObject({ code: 'functions/permission-denied' });

    const now = Date.now();
    const { meetingId: later } = await olivia.call<{ meetingId: string }>('createMeeting', {
      title: 'Later', startsAt: now + 3600_000, endsAt: now + 7200_000, participants: [ian.uid],
    });
    await expect(ian.call('cancelMeeting', { meetingId: later })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await olivia.call('cancelMeeting', { meetingId: later });
    expect((await getDoc(doc(ian.db, 'meetings', later))).get('status')).toBe('cancelled');
    await expect(ian.call('liveKitToken', { room: `meeting_${later}` })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await deleteApp(g.app);
  });
});

describe('browser QR sign-in', () => {
  it('hands out the approved sign-in token only once', async () => {
    const web = await guest();
    const requestId = 'a'.repeat(48) + Date.now().toString(16).padStart(16, '0');
    await web.call('createDeviceLink', {
      requestId, displayCode: 'MEET12ABCD', deviceId: `web-${Date.now()}`, deviceName: 'Chrome', deviceType: 'web', os: 'macOS', platform: 'web', app: 'messenger',
    });
    await olivia.call('claimDeviceLink', { requestId, app: 'messenger' });
    const first = await web.call<{ customToken: string | null }>('getDeviceLink', { requestId });
    expect(first.customToken).toBeTruthy();
    await expect(web.call('getDeviceLink', { requestId })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
    // Someone else's session cannot poll it at all.
    const other = await guest();
    await expect(other.call('getDeviceLink', { requestId })).rejects.toMatchObject({ code: 'functions/not-found' });
    await Promise.all([deleteApp(web.app), deleteApp(other.app)]);
  });
});

describe('open in browser from the app', () => {
  it('signs the browser in once as the user, who then joins with their ChitChat name', async () => {
    const { meetingId } = await instantMeeting(false);
    await expect(una.call('createMeetingSignInLink', { meetingId })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    const { code } = await ian.call<{ code: string }>('createMeetingSignInLink', { meetingId });
    expect(code).toMatch(/^[A-Za-z0-9_-]{43}$/);

    // The browser has no session yet.
    const browser = client();
    const deviceId = `web-meet-${Date.now()}`;
    const r = await browser.call<{ customToken: string; meetingId: string }>('redeemMeetingSignInLink', { code, deviceId, deviceName: 'Chrome on macOS', os: 'macOS' });
    expect(r.meetingId).toBe(meetingId);
    await expect(browser.call('redeemMeetingSignInLink', { code, deviceId })).rejects.toMatchObject({ code: 'functions/failed-precondition' });

    const cred = await signInWithCustomToken(browser.auth, r.customToken);
    expect(cred.user.uid).toBe(ian.uid);
    expect((await cred.user.getIdTokenResult()).claims).toMatchObject({ companion: true, deviceId, app: 'business' });
    // It is one of Ian's linked devices, so the phone can remove it.
    const row = await getDoc(doc(ian.db, `users/${ian.uid}/linkedDevices/${deviceId}`));
    expect(row.get('isCompanion')).toBe(true);
    expect(row.get('name')).toBe('Chrome on macOS');

    // Joins as an invitee under the profile name, with no waiting room.
    expect(await browser.call('requestMeetingJoin', { meetingId })).toEqual({ state: 'admitted' });
    const room = await browser.call<{ role: string }>('joinMeetingRoom', { meetingId });
    expect(room.role).toBe('participant');
    const mine = await getDoc(doc(browser.db, `meetings/${meetingId}/participants/${ian.uid}`));
    expect(mine.data()).toMatchObject({ kind: 'user', displayName: 'Ian' });
    // A companion cannot mint more links (primary phone only).
    await expect(browser.call('createMeetingSignInLink', { meetingId })).rejects.toMatchObject({ code: 'functions/permission-denied' });
    await deleteApp(browser.app);
  });

  it('refuses made-up codes', async () => {
    const browser = client();
    await expect(browser.call('redeemMeetingSignInLink', { code: 'x'.repeat(43), deviceId: 'web-x' })).rejects.toMatchObject({ code: 'functions/failed-precondition' });
    await deleteApp(browser.app);
  });
});
