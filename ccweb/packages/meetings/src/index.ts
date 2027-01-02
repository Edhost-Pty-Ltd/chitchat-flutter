'use client';
// ─── Meeting data for the web: callables + live Firestore reads ─────────────
import { useEffect, useState } from 'react';
import {
      addDoc, collection, deleteDoc, deleteField, doc, increment, setDoc, updateDoc, getDoc, limit, onSnapshot, orderBy, query, serverTimestamp, where, type Timestamp,
} from 'firebase/firestore';
import { getDownloadURL, getStorage, ref as storageRef, uploadBytesResumable } from 'firebase/storage';
import { call, firebase, storageUrl } from '@chitchat/firebase';
import type { AttendanceRow, ChatMessage, Meeting, MeetingRecording, MySticker, Poll, PollVote, StickerRef, MeetingPreview, MeetingStatus, Participant, ParticipantState } from './model';

export * from './model';

const millis = (v: unknown): number | null => (v && typeof (v as Timestamp).toMillis === 'function' ? (v as Timestamp).toMillis() : null);
const strings = (v: unknown): string[] => (Array.isArray(v) ? (v as string[]) : []);

// ── Callables (ccmobile/functions/src/meetings/meetings.service.ts) ──

export interface CreateMeetingInput {
  title: string;
  description?: string;
  instant?: boolean;
  durationMinutes?: number;
  startsAt?: number;
  endsAt?: number;
  participants?: string[];
  guestAccess: boolean;
}

export const meetingsApi = {
  create: (input: CreateMeetingInput) => call<CreateMeetingInput, { meetingId: string }>('createMeeting', { ...input, type: 'online' } as CreateMeetingInput),
  preview: (meetingId: string) => call<{ meetingId: string }, MeetingPreview>('getMeetingPreview', { meetingId }),
  requestJoin: (meetingId: string, accessCode?: string, displayName?: string) =>
    call<object, { state: ParticipantState }>('requestMeetingJoin', {
      meetingId, ...(accessCode ? { accessCode } : {}), ...(displayName ? { displayName } : {}),
    }),
  /** Knock: join the waiting room without an access code. The host admits or denies. */
  knock: (meetingId: string, displayName?: string, avatar?: string) =>
    call<object, { state: ParticipantState }>('knockMeeting', {
      meetingId, ...(displayName ? { displayName } : {}), ...(avatar ? { avatar } : {}),
    }),
  /** Look up a ChitChat user's display name by phone number. */
  lookupGuest: (phone: string) =>
    call<{ phone: string }, { found: boolean; displayName: string | null }>('lookupMeetingGuest', { phone }),
  joinRoom: (meetingId: string) =>
    call<{ meetingId: string }, { token: string; url: string; room: string; role: string; identity: string }>('joinMeetingRoom', { meetingId }),
  respond: (meetingId: string, participantId: string, admit: boolean) =>
    call('respondToJoinRequest', { meetingId, participantId, admit }),
  remove: (meetingId: string, participantId: string) => call('removeMeetingParticipant', { meetingId, participantId }),
  /** Copy a sticker from the meeting chat into my ChitChat collection. */
  saveSticker: (meetingId: string, messageId: string) =>
    call<object, { saved: boolean; reason: 'yours' | 'exists' | null }>('saveMeetingSticker', { meetingId, messageId }),
  /** As a guest, before signing in: a one-time ticket that keeps my seat. */
  guestUpgradeTicket: (meetingId: string) =>
    call<{ meetingId: string }, { ticket: string }>('createGuestUpgradeTicket', { meetingId }),
  /** After signing in: take over the guest seat under my ChitChat account. */
  claimGuestSeat: (ticket: string) => call<{ ticket: string }, { meetingId: string }>('claimGuestSeat', { ticket }),
      startRecording: (meetingId: string) => call<{ meetingId: string }, { recording: boolean }>('startMeetingRecording', { meetingId }),
  stopRecording: (meetingId: string) => call<{ meetingId: string }, { recording: boolean }>('stopMeetingRecording', { meetingId }),
  recordings: (meetingId: string) =>
    call<{ meetingId: string }, { recordings: MeetingRecording[] }>('getMeetingRecordings', { meetingId }),
  /** Host: put one person on everyone's main stage (null clears it). */
  setSpotlight: (meetingId: string, participantId: string | null) =>
    call('setMeetingSpotlight', { meetingId, participantId }),
  mute: (meetingId: string, participantId: string) => call('muteMeetingParticipant', { meetingId, participantId }),
  muteAll: (meetingId: string) => call<{ meetingId: string }, { muted: number }>('muteAllMeetingParticipants', { meetingId }),
  settings: (meetingId: string, s: { locked?: boolean; guestAccess?: boolean; rotateAccessCode?: boolean }) =>
    call('updateMeetingSettings', { meetingId, ...s }),
  setHost: (meetingId: string, participantId: string, host: boolean) => call('setMeetingHost', { meetingId, participantId, host }),
  end: (meetingId: string) => call('endMeeting', { meetingId }),
  cancel: (meetingId: string) => call('cancelMeeting', { meetingId }),
};

// ── Mapping ──

export function toMeeting(id: string, m: Record<string, unknown>): Meeting {
  return {
    id,
    title: (m.title as string) ?? 'Meeting',
    description: (m.description as string) ?? (m.notes as string) ?? '',
    organizerId: (m.organizerId as string) ?? '',
    organizerName: (m.organizerName as string) ?? 'ChitChat user',
    organizerApp: (m.organizerApp as Meeting['organizerApp']) ?? null,
    participants: strings(m.participants),
    hosts: strings(m.hosts).length > 0 ? strings(m.hosts) : [m.organizerId as string],
    removed: strings(m.removed),
    startsAt: millis(m.startsAt) ?? 0,
    endsAt: millis(m.endsAt) ?? 0,
    status: (m.status as MeetingStatus) ?? 'scheduled',
    type: (m.type as Meeting['type']) ?? 'online',
    guestAccess: m.guestAccess === true,
    accessCode: (m.accessCode as string) ?? '',
    locked: m.locked === true,
    instant: m.instant === true,
    room: (m.room as string) ?? `meeting_${id}`,
  };
}

function toParticipant(id: string, p: Record<string, unknown>): Participant {
  return {
    id,
    uid: (p.uid as string) ?? id,
    displayName: (p.displayName as string) ?? 'Guest',
    kind: p.kind === 'user' ? 'user' : 'guest',
    role: (p.role as Participant['role']) ?? 'guest',
    state: (p.state as ParticipantState) ?? 'waiting',
    invited: p.invited === true,
    requestedAt: millis(p.requestedAt),
  };
}

// ── Live reads ──

type Live<T> = { data: T; error: Error | null; loading: boolean };

function useLive<T>(initial: T, subscribe: ((next: (v: T) => void, fail: (e: Error) => void) => () => void) | null, deps: unknown[]): Live<T> {
  const [state, setState] = useState<Live<T>>({ data: initial, error: null, loading: subscribe !== null });
  useEffect(() => {
    if (!subscribe) return;
    return subscribe(
      (data) => setState({ data, error: null, loading: false }),
      (error) => setState((s) => ({ ...s, error, loading: false })),
    );
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  return state;
}

/** meetings/{id}: invitees only (null for guests). */
export function useMeeting(meetingId: string, enabled: boolean): Live<Meeting | null> {
  return useLive<Meeting | null>(null, enabled ? (next, fail) =>
    onSnapshot(doc(firebase().db, 'meetings', meetingId), (s) => next(s.exists() ? toMeeting(s.id, s.data()) : null), fail)
    : null, [meetingId, enabled]);
}

/** My own participants row (a guest learns here that it was admitted). */
export function useMyParticipant(meetingId: string, uid: string | null): Live<Participant | null> {
  return useLive<Participant | null>(null, uid ? (next, fail) =>
    onSnapshot(doc(firebase().db, `meetings/${meetingId}/participants/${uid}`), (s) => next(s.exists() ? toParticipant(s.id, s.data()) : null), fail)
    : null, [meetingId, uid]);
}

/** Everyone's rows: admitted people and invitees (hosts use it for the waiting room). */
export function useParticipants(meetingId: string, enabled: boolean): Live<Participant[]> {
  return useLive<Participant[]>([], enabled ? (next, fail) =>
    onSnapshot(collection(firebase().db, `meetings/${meetingId}/participants`), (q) => next(q.docs.map((d) => toParticipant(d.id, d.data()))), fail)
    : null, [meetingId, enabled]);
}

export function useChat(meetingId: string, enabled: boolean): Live<ChatMessage[]> {
  return useLive<ChatMessage[]>([], enabled ? (next, fail) =>
    onSnapshot(
      query(collection(firebase().db, `meetings/${meetingId}/messages`), orderBy('createdAt'), limit(500)),
      (q) => next(q.docs.map((d) => {
        const m = d.data({ serverTimestamps: 'estimate' });
        return {
          id: d.id, senderId: m.senderId, senderName: m.senderName, senderKind: m.senderKind === 'user' ? 'user' : 'guest',
          text: m.text ?? '', fileUrl: m.fileUrl, fileName: m.fileName, fileType: m.fileType,
          sticker: m.sticker && typeof m.sticker.path === 'string' ? (m.sticker as StickerRef) : undefined,
                    stickerUrl: typeof m.stickerUrl === 'string' ? m.stickerUrl : undefined,
          pollId: typeof m.pollId === 'string' ? m.pollId : undefined,
          reactions: (m.reactions && typeof m.reactions === 'object' ? m.reactions : {}) as Record<string, string>,
          createdAt: millis(m.createdAt),
        } satisfies ChatMessage;
      })),
      fail,
    ) : null, [meetingId, enabled]);
}

/** Rules check the name and kind against my participants row. */
export async function sendChat(meetingId: string, me: Participant, text: string): Promise<void> {
  const body = text.trim().slice(0, 2000);
  if (!body) return;
  await addDoc(collection(firebase().db, `meetings/${meetingId}/messages`), {
    senderId: me.uid, senderName: me.displayName, senderKind: me.kind, text: body, createdAt: serverTimestamp(),
  });
}

// ── Polls ────────────────────────────────────────────────────────────────────
/** Host: ask a poll; it appears as a card in the chat. */
export async function createPoll(
  meetingId: string,
  me: Participant,
  input: { question: string; options: string[]; multi: boolean; anonymous: boolean },
): Promise<void> {
  const pollRef = await addDoc(collection(firebase().db, `meetings/${meetingId}/polls`), {
    question: input.question.trim().slice(0, 300),
    options: input.options.map((o) => o.trim().slice(0, 120)).filter(Boolean),
    multi: input.multi,
    anonymous: input.anonymous,
    createdBy: me.uid,
    createdByName: me.displayName,
    createdAt: serverTimestamp(),
    closed: false,
  });
  await addDoc(collection(firebase().db, `meetings/${meetingId}/messages`), {
    senderId: me.uid, senderName: me.displayName, senderKind: me.kind, text: '', pollId: pollRef.id, createdAt: serverTimestamp(),
  });
}

export async function votePoll(meetingId: string, pollId: string, me: Participant, choices: number[]): Promise<void> {
  const ref = doc(firebase().db, `meetings/${meetingId}/polls/${pollId}/votes/${me.uid}`);
  if (!choices.length) {
    await deleteDoc(ref);
    return;
  }
  await setDoc(ref, { choices, name: me.displayName.slice(0, 80), at: serverTimestamp() });
}

export async function closePoll(meetingId: string, pollId: string): Promise<void> {
  await updateDoc(doc(firebase().db, `meetings/${meetingId}/polls/${pollId}`), { closed: true, closedAt: serverTimestamp() });
}

export function usePoll(meetingId: string, pollId: string): Live<Poll | null> {
  return useLive<Poll | null>(null, (next, fail) =>
    onSnapshot(doc(firebase().db, `meetings/${meetingId}/polls/${pollId}`), (s) => {
      const m = s.data();
      if (!m) return next(null);
      next({
        id: s.id,
        question: String(m.question ?? ''),
        options: Array.isArray(m.options) ? m.options.map(String) : [],
        multi: m.multi === true,
        anonymous: m.anonymous === true,
        createdBy: String(m.createdBy ?? ''),
        createdByName: String(m.createdByName ?? ''),
        createdAt: ms(m.createdAt),
        closed: m.closed === true,
      });
    }, fail), [meetingId, pollId]);
}

export function usePollVotes(meetingId: string, pollId: string): Live<PollVote[]> {
  return useLive<PollVote[]>([], (next, fail) =>
    onSnapshot(collection(firebase().db, `meetings/${meetingId}/polls/${pollId}/votes`), (q) => next(q.docs.map((d) => {
      const m = d.data();
      return { uid: d.id, name: String(m.name ?? ''), choices: Array.isArray(m.choices) ? m.choices.filter((c: unknown) => typeof c === 'number') : [] };
    })), fail), [meetingId, pollId]);
}

// ── Attendance (host Insights) ───────────────────────────────────────────────
const attendanceDoc = (meetingId: string, uid: string) => doc(firebase().db, `meetings/${meetingId}/attendance/${uid}`);
const ms = (v: unknown): number | null => (v && typeof (v as Timestamp).toMillis === 'function' ? (v as Timestamp).toMillis() : null);

/** I joined (or rejoined) the room. */
export async function attendanceJoined(meetingId: string, me: Participant): Promise<void> {
  const ref = attendanceDoc(meetingId, me.uid);
  const snap = await getDoc(ref).catch(() => null);
  await setDoc(ref, {
    uid: me.uid, name: me.displayName, kind: me.kind,
    ...(snap?.exists() ? {} : { firstJoinedAt: serverTimestamp(), totalMs: 0, interruptions: 0, handRaises: 0 }),
    lastJoinedAt: serverTimestamp(), lastSeenAt: serverTimestamp(),
    sessions: increment(1), online: true,
  }, { merge: true });
}

/** Every 30 s while I am in the room. */
export async function attendanceHeartbeat(meetingId: string, uid: string, elapsedMs: number): Promise<void> {
  await updateDoc(attendanceDoc(meetingId, uid), { lastSeenAt: serverTimestamp(), totalMs: increment(Math.round(elapsedMs)), online: true });
}

/** My connection dropped and came back. */
export async function attendanceInterrupted(meetingId: string, uid: string): Promise<void> {
  await updateDoc(attendanceDoc(meetingId, uid), { interruptions: increment(1), lastSeenAt: serverTimestamp() });
}

export async function attendanceHand(meetingId: string, uid: string): Promise<void> {
  await updateDoc(attendanceDoc(meetingId, uid), { handRaises: increment(1) });
}

/** I left (best effort: a closed tab shows up as lastSeenAt going stale). */
export async function attendanceLeft(meetingId: string, uid: string, elapsedMs: number): Promise<void> {
  await updateDoc(attendanceDoc(meetingId, uid), {
    online: false, lastLeftAt: serverTimestamp(), lastSeenAt: serverTimestamp(), totalMs: increment(Math.round(elapsedMs)),
  });
}

/** Everyone's attendance (hosts only, firestore.rules). */
export function useAttendance(meetingId: string, enabled: boolean): Live<AttendanceRow[]> {
  return useLive<AttendanceRow[]>([], enabled ? (next, fail) =>
    onSnapshot(collection(firebase().db, `meetings/${meetingId}/attendance`), (q) => next(q.docs.map((d) => {
      const m = d.data({ serverTimestamps: 'estimate' });
      // No heartbeat for 90 s: they are gone even if the tab never said so.
      const seen = ms(m.lastSeenAt);
      return {
        uid: d.id,
        name: typeof m.name === 'string' ? m.name : 'Someone',
        kind: m.kind === 'guest' ? 'guest' : 'user',
        firstJoinedAt: ms(m.firstJoinedAt), lastJoinedAt: ms(m.lastJoinedAt), lastSeenAt: seen, lastLeftAt: ms(m.lastLeftAt),
        sessions: typeof m.sessions === 'number' ? m.sessions : 1,
        interruptions: typeof m.interruptions === 'number' ? m.interruptions : 0,
        totalMs: typeof m.totalMs === 'number' ? m.totalMs : 0,
        online: m.online === true && seen !== null && Date.now() - seen < 90_000,
        handRaises: typeof m.handRaises === 'number' ? m.handRaises : 0,
      } satisfies AttendanceRow;
    })), fail)
    : null, [meetingId, enabled]);
}

/** Send one of my ChitChat stickers to the meeting chat. */
export async function sendSticker(meetingId: string, me: Participant, s: MySticker): Promise<void> {
  const sticker: StickerRef = {
    path: s.path, kind: s.kind, w: s.w, h: s.h,
    ...(s.startMs !== undefined ? { startMs: s.startMs } : {}),
    ...(s.endMs !== undefined ? { endMs: s.endMs } : {}),
  };
  await addDoc(collection(firebase().db, `meetings/${meetingId}/messages`), {
    senderId: me.uid, senderName: me.displayName, senderKind: me.kind, text: '',
    sticker, stickerUrl: s.url, createdAt: serverTimestamp(),
  });
}

/** My sticker collection from the ChitChat app, newest first, with file URLs. */
export function useMyStickers(uid: string | null): Live<MySticker[]> {
  return useLive<MySticker[]>([], uid ? (next, fail) =>
    onSnapshot(
      query(collection(firebase().db, `users/${uid}/stickers`), orderBy('createdAt', 'desc'), limit(200)),
      (q) => {
        void Promise.all(q.docs.map(async (d) => {
          const m = d.data();
          const path = typeof m.path === 'string' ? m.path : '';
          const url = path ? await storageUrl(path) : null;
          if (!url) return null;
          return {
            id: d.id, path, url, kind: m.kind === 'video' ? 'video' : 'image',
            w: typeof m.width === 'number' ? m.width : 512, h: typeof m.height === 'number' ? m.height : 512,
            ...(typeof m.startMs === 'number' ? { startMs: m.startMs } : {}),
            ...(typeof m.endMs === 'number' ? { endMs: m.endMs } : {}),
          } satisfies MySticker;
        })).then((list) => next(list.filter((x): x is MySticker => x !== null)));
      },
      fail,
    ) : null, [uid]);
}

/** Set (or clear with null) my reaction on a chat message. */
export async function reactToMessage(meetingId: string, messageId: string, uid: string, emoji: string | null): Promise<void> {
  await updateDoc(doc(firebase().db, `meetings/${meetingId}/messages/${messageId}`), {
    [`reactions.${uid}`]: emoji ?? deleteField(),
  });
}

/** Built-in guest avatars. The id is sent as `preset:<id>`. */
export const GUEST_AVATARS: { id: string; emoji: string; from: string; to: string }[] = [
  { id: 'fox', emoji: '🦊', from: '#f97316', to: '#b45309' },
  { id: 'panda', emoji: '🐼', from: '#64748b', to: '#1e293b' },
  { id: 'lion', emoji: '🦁', from: '#eab308', to: '#a16207' },
  { id: 'owl', emoji: '🦉', from: '#8b5cf6', to: '#4c1d95' },
  { id: 'frog', emoji: '🐸', from: '#22c55e', to: '#166534' },
  { id: 'koala', emoji: '🐨', from: '#06b6d4', to: '#155e75' },
  { id: 'rocket', emoji: '🚀', from: '#ec4899', to: '#9d174d' },
  { id: 'star', emoji: '⭐', from: '#3b82f6', to: '#1e3a8a' },
];

/** Upload a guest's own avatar for this meeting; returns the value to pass to `knock`. */
export async function uploadGuestAvatar(meetingId: string, uid: string, file: File): Promise<string> {
  if (!file.type.startsWith('image/')) throw new Error('Choose an image file.');
  if (file.size > 2 * 1024 * 1024) throw new Error('Choose an image smaller than 2 MB.');
  const storage = getStorage(firebase().app);
  const path = `meetings/${meetingId}/avatars/${uid}_${Date.now()}`;
  await uploadBytesResumable(storageRef(storage, path), file, { contentType: file.type });
  return `path:${path}`;
}

/** Upload a file to Storage and post it as a chat message. Max 25 MB. */
export async function sendChatFile(meetingId: string, me: Participant, file: File): Promise<void> {
  const storage = getStorage(firebase().app);
  const path = `meetings/${meetingId}/chat/${Date.now()}_${file.name.replace(/[^A-Za-z0-9._-]/g, '_')}`;
  const task = uploadBytesResumable(storageRef(storage, path), file, { contentType: file.type || 'application/octet-stream' });
  await new Promise<void>((resolve, reject) => task.on('state_changed', null, reject, resolve));
  const fileUrl = await getDownloadURL(task.snapshot.ref);
  await addDoc(collection(firebase().db, `meetings/${meetingId}/messages`), {
    senderId: me.uid,
    senderName: me.displayName,
    senderKind: me.kind,
    text: '',
    fileUrl,
    fileName: file.name,
    fileType: file.type || 'application/octet-stream',
    createdAt: serverTimestamp(),
  });
}

/** My meetings (ChitChat users), newest first by start. */
export function useMyMeetings(uid: string | null): Live<Meeting[]> {
  return useLive<Meeting[]>([], uid ? (next, fail) =>
    onSnapshot(
      query(collection(firebase().db, 'meetings'), where('participants', 'array-contains', uid), orderBy('startsAt'), limit(200)),
      (q) => next(q.docs.map((d) => toMeeting(d.id, d.data()))),
      fail,
    ) : null, [uid]);
}

export async function displayNameOf(uid: string): Promise<string | null> {
  const s = await getDoc(doc(firebase().db, 'users', uid));
  return (s.get('displayName') as string | undefined) ?? null;
}

export interface Profile {
  displayName: string;
  photoUrl: string | null;
  app: 'messenger' | 'business' | null;
}

/** The signed-in ChitChat user's own profile (name and photo), for the lobby. */
export function useProfile(uid: string | null): Profile | null {
  const [profile, setProfile] = useState<Profile | null>(null);
  useEffect(() => {
    if (!uid) return;
    let live = true;
    void (async () => {
      const s = await getDoc(doc(firebase().db, 'users', uid));
      const photoUrl = await storageUrl(s.get('photoPath') as string | undefined);
      const app = s.get('registeredApp') ?? s.get('app');
      if (live) setProfile({
        displayName: (s.get('displayName') as string | undefined) ?? 'ChitChat user',
        photoUrl,
        app: app === 'business' || app === 'messenger' ? app : null,
      });
    })().catch(() => undefined);
    return () => { live = false; };
  }, [uid]);
  return uid ? profile : null;
}

/** Photo for a Storage path (LiveKit metadata photoPath); null for guests and hidden photos. */
export function usePhotoUrl(path: string | null | undefined): string | null {
  const [url, setUrl] = useState<{ path: string; url: string | null } | null>(null);
  useEffect(() => {
    if (!path) return;
    let live = true;
    void storageUrl(path).then((u) => { if (live) setUrl({ path, url: u }); });
    return () => { live = false; };
  }, [path]);
  return path && url?.path === path ? url.url : null;
}
