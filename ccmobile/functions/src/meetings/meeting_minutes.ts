// ─── Meeting report ──────────────────────────────────────────────────────────
// When a meeting ends (status flips to "ended"), the organiser gets one
// message in their own "You" chat: a meeting report card (message type
// "meeting", meeting.kind "report") with
//   • the chat transcript, each line labelled with who sent it ("You" for
//     the organiser), files / stickers / polls kept as such;
//   • attendance (time in the meeting, %, interruptions, consistent);
//   • poll results;
//   • recordings (the app fetches a download link with getMeetingRecordings).
// The app draws it as a card and a full report screen (meeting_report.dart).
// `text` is a short summary for the inbox preview and older app versions.
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { FIRESTORE_DATABASE_ID, REGION } from '../config/environment';
import { ensureSelfChat } from '../chats/chats.service';
import { log } from '../utils/logger';

const MAX_LINES = 600;
const MAX_TEXT = 1000;
/** Keep the message well under Firestore's 1 MiB document limit. */
const MAX_BYTES = 700_000;

const ms = (v: unknown): number | null => (v instanceof Timestamp ? v.toMillis() : null);

interface Line {
  n: string; // sender name ("You" for the organiser)
  s: string; // sender uid
  me: boolean;
  k: 'text' | 'file' | 'sticker' | 'poll';
  t: string;
  at: number | null;
  u?: string; // file / sticker URL
  f?: string; // file name
  ft?: string; // file type
}

export const onMeetingEnded = onDocumentWritten(
  { database: FIRESTORE_DATABASE_ID, document: 'meetings/{meetingId}', region: REGION, retry: false, timeoutSeconds: 120 },
  async (event) => {
    const before = event.data?.before.data() as Record<string, unknown> | undefined;
    const after = event.data?.after.data() as Record<string, unknown> | undefined;
    if (!after) return;
    const wasOpen = before?.status === 'scheduled' || before?.status === 'active';
    if (!wasOpen || after.status !== 'ended') return;
    const meetingId = event.params.meetingId;
    const organizerId = after.organizerId as string | undefined;
    if (!organizerId) return;
    const ref = db.collection('meetings').doc(meetingId);

    const [messages, attendance, polls, recordings] = await Promise.all([
      ref.collection('messages').orderBy('createdAt').limit(MAX_LINES).get(),
      ref.collection('attendance').get(),
      ref.collection('polls').orderBy('createdAt').limit(50).get(),
      ref.collection('recordings').limit(20).get(),
    ]);

    const title = (after.title as string | undefined) ?? 'Meeting';
    const startedAt = ms(after.startedAt) ?? ms(after.startsAt);
    const endedAt = ms(after.endedAt) ?? Date.now();
    const durationMs = startedAt ? Math.max(0, endedAt - startedAt) : 0;

    // ── Chat transcript ──
    const transcript: Line[] = [];
    for (const d of messages.docs) {
      const m = d.data();
      const s = String(m.senderId ?? '');
      const base = {
        n: s === organizerId ? 'You' : String(m.senderName ?? 'Guest'),
        s,
        me: s === organizerId,
        at: ms(m.createdAt),
      };
      if (typeof m.pollId === 'string') {
        const poll = polls.docs.find((p) => p.id === m.pollId);
        transcript.push({ ...base, k: 'poll', t: String(poll?.get('question') ?? 'Poll') });
      } else if (m.sticker && typeof m.stickerUrl === 'string') {
        transcript.push({ ...base, k: 'sticker', t: 'Sticker', u: m.stickerUrl });
      } else if (typeof m.fileUrl === 'string') {
        transcript.push({ ...base, k: 'file', t: String(m.fileName ?? 'File'), u: m.fileUrl, f: m.fileName, ft: m.fileType });
      } else if (typeof m.text === 'string' && m.text.trim()) {
        transcript.push({ ...base, k: 'text', t: m.text.slice(0, MAX_TEXT) });
      }
    }

    // ── Attendance ──
    const span = Math.max(60_000, durationMs);
    const attendees = attendance.docs.map((d) => {
      const a = d.data();
      const totalMs = typeof a.totalMs === 'number' ? a.totalMs : 0;
      const sessions = typeof a.sessions === 'number' ? a.sessions : 1;
      const drops = (typeof a.interruptions === 'number' ? a.interruptions : 0) + Math.max(0, sessions - 1);
      const pct = Math.min(100, Math.round((totalMs / span) * 100));
      return {
        name: d.id === organizerId ? 'You' : String(a.name ?? 'Someone'),
        kind: a.kind === 'guest' ? 'guest' : 'user',
        joinedAt: ms(a.firstJoinedAt),
        leftAt: ms(a.lastLeftAt),
        totalMs,
        pct,
        drops,
        handRaises: typeof a.handRaises === 'number' ? a.handRaises : 0,
        consistent: drops === 0 && pct >= 90,
      };
    }).sort((a, b) => b.pct - a.pct);

    // ── Polls ──
    const pollResults = await Promise.all(polls.docs.map(async (p) => {
      const votes = await p.ref.collection('votes').get();
      const options = ((p.get('options') as string[] | undefined) ?? []).map((label, i) => ({
        label,
        votes: votes.docs.filter((v) => ((v.get('choices') as number[] | undefined) ?? []).includes(i)).length,
      }));
      const top = Math.max(0, ...options.map((o) => o.votes));
      return {
        question: String(p.get('question') ?? ''),
        total: votes.size,
        options,
        winner: top > 0 ? options.filter((o) => o.votes === top).map((o) => o.label) : [],
      };
    }));

    const report = {
      kind: 'report',
      meetingId,
      title,
      startedAt,
      endedAt,
      durationMs,
      messageCount: messages.size,
      attendees,
      polls: pollResults,
      recordings: recordings.docs.map((r) => ({ id: r.id, startedAt: ms(r.get('startedAt')), stoppedAt: ms(r.get('stoppedAt')) })),
      transcript,
      truncated: messages.size >= MAX_LINES,
    };
    // Very long chats: drop the oldest lines until the report fits.
    while (transcript.length > 20 && Buffer.byteLength(JSON.stringify(report)) > MAX_BYTES) {
      transcript.splice(0, 50);
      report.truncated = true;
    }

    const mins = Math.max(1, Math.round(durationMs / 60_000));
    const summary = [
      `📋 Meeting report: ${title}`,
      `${mins} min · ${attendees.length} attended · ${messages.size} message${messages.size === 1 ? '' : 's'}`,
      ...(pollResults.length ? [`📊 ${pollResults.length} poll${pollResults.length === 1 ? '' : 's'}`] : []),
      ...(report.recordings.length ? [`🎬 ${report.recordings.length} recording${report.recordings.length === 1 ? '' : 's'}`] : []),
    ].join('\n');

    try {
      const chatId = await ensureSelfChat(organizerId);
      await db.collection(`chats/${chatId}/messages`).add({
        senderId: organizerId,
        type: 'meeting',
        text: summary,
        meeting: report,
        createdAt: FieldValue.serverTimestamp(),
        deliveredTo: {},
        readBy: {},
        reactions: {},
      });
      await db.doc(`users/${organizerId}/inbox/${chatId}`).set(
        // The preview itself comes from onMessageCreated (a LastMessage map);
        // only the unread badge here, so the organiser notices the report.
        { unreadCount: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      );
      log.info('meeting report sent', { meetingId, lines: transcript.length, attendees: attendees.length, polls: pollResults.length });
    } catch (err) {
      log.error('failed to send meeting report', { meetingId, err: String(err) });
    }
  },
);
