// ─── Meeting minutes ─────────────────────────────────────────────────────────
// When a meeting ends (status flips to "ended"), collect all chat messages and
// send a formatted transcript to the organiser's ChitChat inbox so they have
// the minutes without leaving the app. The message shows each speaker's name
// and "You" for the organiser's own messages.
import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { db } from '../config/firebase_admin';
import { FIRESTORE_DATABASE_ID, REGION } from '../config/environment';
import { ensureSelfChat } from '../chats/chats.service';
import { log } from '../utils/logger';

export const onMeetingEnded = onDocumentWritten(
  {
    database: FIRESTORE_DATABASE_ID,
    document: 'meetings/{meetingId}',
    region: REGION,
    retry: false,
  },
  async (event) => {
    const before = event.data?.before.data() as Record<string, unknown> | undefined;
    const after = event.data?.after.data() as Record<string, unknown> | undefined;
    if (!after) return;

    // Only fire when the status transitions to "ended" (not cancelled/expired,
    // not a re-write of an already-ended meeting).
    const wasOpen = before?.status === 'scheduled' || before?.status === 'active';
    if (!wasOpen || after.status !== 'ended') return;

    const meetingId = event.params.meetingId;
    const organizerId = after.organizerId as string | undefined;
    if (!organizerId) return;

    // Collect all chat messages, oldest first.
    const snap = await db
      .collection(`meetings/${meetingId}/messages`)
      .orderBy('createdAt')
      .limit(500)
      .get();

    if (snap.empty) {
      log.info('meeting ended with no chat messages', { meetingId });
      return;
    }

    const title = (after.title as string | undefined) ?? 'Meeting';
    const startedAt: Timestamp | null = (after.startedAt as Timestamp | undefined) ?? null;
    const endedAt: Timestamp | null = (after.endedAt as Timestamp | undefined) ?? null;

    // Format the transcript. The organiser's messages are labelled "You".
    const lines: string[] = [
      `📋 Meeting minutes — ${title}`,
      startedAt ? `🕐 ${startedAt.toDate().toLocaleString('en-ZA', { timeZone: 'Africa/Johannesburg', dateStyle: 'medium', timeStyle: 'short' })}` : '',
      endedAt ? `⏱ Ended ${endedAt.toDate().toLocaleString('en-ZA', { timeZone: 'Africa/Johannesburg', timeStyle: 'short' })}` : '',
      `👥 ${snap.size} message${snap.size === 1 ? '' : 's'}`,
      '',
      '─────────────────────',
    ].filter(Boolean);

    for (const doc of snap.docs) {
      const m = doc.data() as Record<string, unknown>;
      const senderId = m.senderId as string;
      const name = senderId === organizerId ? 'You' : (m.senderName as string | undefined) ?? 'Guest';
      const time = m.createdAt instanceof Timestamp
        ? m.createdAt.toDate().toLocaleTimeString('en-ZA', { timeZone: 'Africa/Johannesburg', hour: '2-digit', minute: '2-digit' })
        : '';
      const fileUrl = m.fileUrl as string | undefined;
      const fileName = m.fileName as string | undefined;
      const text = m.text as string | undefined;

      if (fileUrl) {
        lines.push(`[${time}] ${name}: 📎 ${fileName ?? 'File'} — ${fileUrl}`);
      } else if (text) {
        lines.push(`[${time}] ${name}: ${text}`);
      }
    }

    lines.push('─────────────────────');
    lines.push(`Meeting link: ${meetingId}`);

    const transcript = lines.join('\n');

    // Send as a system message in the organiser's own chat with themselves
    // (a "saved messages" / "Me" chat). If that doesn't exist, skip gracefully.
    // We use a direct chat with the organiser as both sides, which is the
    // pattern used for self-messages in ChitChat.
    try {
      const chatId = await ensureSelfChat(organizerId);
      await db.collection(`chats/${chatId}/messages`).add({
        senderId: organizerId,
        type: 'meeting_minutes',
        text: transcript,
        meetingId,
        meetingTitle: title,
        createdAt: FieldValue.serverTimestamp(),
        deliveredTo: {},
        readBy: {},
        reactions: {},
      });
      // Bump the inbox unread count so the organiser sees it.
      await db.doc(`users/${organizerId}/inbox/${chatId}`).set(
        { lastMessage: transcript.slice(0, 100), unreadCount: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() },
        { merge: true },
      );
      log.info('meeting minutes sent to organiser', { meetingId, organizerId, messages: snap.size });
    } catch (err) {
      log.error('failed to send meeting minutes', { meetingId, organizerId, err: String(err) });
    }
  },
);
