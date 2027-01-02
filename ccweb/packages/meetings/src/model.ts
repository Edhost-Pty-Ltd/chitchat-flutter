// Meeting types and pure helpers (mirrors ccmobile/functions/src/meetings).

export type MeetingStatus = 'scheduled' | 'active' | 'ended' | 'cancelled' | 'expired';
export type ParticipantState = 'waiting' | 'admitted' | 'denied' | 'removed';
export type ParticipantKind = 'user' | 'guest';
export type ParticipantRole = 'host' | 'participant' | 'guest';

export interface MeetingPreview {
  meetingId: string;
  title: string;
  organizerName: string;
  organizerApp: 'messenger' | 'business' | null;
  startsAt: number;
  endsAt: number;
  status: MeetingStatus;
  type: 'online' | 'in-person';
  guestAccess: boolean;
  locked: boolean;
  invited: boolean;
  isHost: boolean;
  myState: ParticipantState | null;
}

/** meetings/{id} as invitees read it. */
export interface Meeting {
  id: string;
  title: string;
  description: string;
  organizerId: string;
  organizerName: string;
  organizerApp: 'messenger' | 'business' | null;
  participants: string[];
  hosts: string[];
  removed: string[];
  startsAt: number;
  endsAt: number;
  status: MeetingStatus;
  type: 'online' | 'in-person';
  guestAccess: boolean;
  accessCode: string;
  locked: boolean;
  instant: boolean;
  room: string;
}

export interface Participant {
  id: string;
  uid: string;
  displayName: string;
  kind: ParticipantKind;
  role: ParticipantRole;
  state: ParticipantState;
  invited: boolean;
  requestedAt: number | null;
}

/** The `sticker` map on a message, same shape as in ChitChat chats. */
export interface StickerRef {
  path: string;
  kind: 'image' | 'video';
  w: number;
  h: number;
  startMs?: number;
  endMs?: number;
}

/** One sticker in my ChitChat collection (users/{uid}/stickers). */
export interface MySticker extends StickerRef {
  id: string;
  url: string;
}

export interface ChatMessage {
  id: string;
  senderId: string;
  senderName: string;
  senderKind: ParticipantKind;
  text: string;
  /** Set when this message is a file attachment. */
  fileUrl?: string;
  fileName?: string;
  fileType?: string;
  /** A ChitChat sticker from the sender's collection. */
  sticker?: StickerRef;
  /** Download URL of the sticker file (guests cannot read Storage directly). */
  stickerUrl?: string;
    /** A poll card (meetings/{id}/polls/{pollId}). */
  pollId?: string;
  /** uid → emoji. */
  reactions: Record<string, string>;
  createdAt: number | null;
}

/** An in-meeting poll. */
export interface Poll {
  id: string;
  question: string;
  options: string[];
  multi: boolean;
  /** Voters' names hidden from everyone. */
  anonymous: boolean;
  createdBy: string;
  createdByName: string;
  createdAt: number | null;
  closed: boolean;
}

export interface PollVote {
  uid: string;
  name: string;
  choices: number[];
}

export interface MeetingRecording {
  id: string;
  status: 'recording' | 'stopped' | 'ready';
  startedAt: number | null;
  stoppedAt: number | null;
  url: string | null;
}

/** One person's attendance (meetings/{id}/attendance/{uid}), for Insights. */
export interface AttendanceRow {
  uid: string;
  name: string;
  kind: ParticipantKind;
  firstJoinedAt: number | null;
  lastJoinedAt: number | null;
  lastSeenAt: number | null;
  lastLeftAt: number | null;
  /** How many times they joined (1 = stayed in since joining). */
  sessions: number;
  /** Connection drops that reconnected. */
  interruptions: number;
  /** Time in the meeting, in ms (heartbeats). */
  totalMs: number;
  online: boolean;
  handRaises: number;
}

/** Quick reactions offered in the chat and on the call controls. */
export const REACTIONS = ['👍', '❤️', '😂', '😮', '😢', '👏', '🎉', '🙏'] as const;

export const OPEN_STATUSES: MeetingStatus[] = ['scheduled', 'active'];
export const isOpen = (s: MeetingStatus) => OPEN_STATUSES.includes(s);

export function statusLabel(s: MeetingStatus): string {
  return { scheduled: 'Scheduled', active: 'Live', ended: 'Ended', cancelled: 'Cancelled', expired: 'Expired' }[s];
}

/** 8-character codes are shown as XXXX-XXXX. */
export function formatAccessCode(code: string): string {
  const c = normalizeAccessCode(code);
  return c.length === 8 ? `${c.slice(0, 4)}-${c.slice(4)}` : c;
}
export function normalizeAccessCode(raw: string): string {
  return raw.replace(/[\s-]/g, '').toUpperCase();
}

export function initials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return '?';
  return (parts[0][0] + (parts.length > 1 ? parts[parts.length - 1][0] : '')).toUpperCase();
}

/** Split tiles into what fits the grid and the "+N more" count. */
export function visibleTiles<T>(items: T[], max: number): { shown: T[]; more: number } {
  if (items.length <= max) return { shown: items, more: 0 };
  return { shown: items.slice(0, max - 1), more: items.length - (max - 1) };
}

export function formatDuration(ms: number): string {
  const total = Math.max(0, Math.floor(ms / 1000));
  const h = Math.floor(total / 3600);
  const m = Math.floor((total % 3600) / 60);
  const s = total % 60;
  const pad = (n: number) => n.toString().padStart(2, '0');
  return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`;
}
