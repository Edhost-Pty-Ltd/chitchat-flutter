// ─── Task lists in chats ─────────────────────────────────────────────────────
// A task list is a chat message of type 'tasks':
//   tasks:    { title, items: [{ id, text }], expiresAt }
//   taskDone: { [itemId]: { by, at } }   (written only here, by toggleTask)
// It is pinned at the top of the chat until expiresAt. Ticking an item goes
// through toggleTask so the others hear about it ("✅ Completed cake, socks ·
// 2/7 done"), and the people it is for get ChitChat Calendar reminders of
// what is left before it ends. taskLists/{chatId}__{messageId} holds the
// job's state (who ticked what since the last message, which reminders went).
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { z } from 'zod';
import { db } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { idSchema, parse, requireUid } from '../utils/validators';
import { log } from '../utils/logger';
import { inLabel, plan } from '../calendar/notice_plan';

const TASK_LISTS = 'taskLists';
/** Ticks are gathered this long, then sent as one message per person. */
const NOTIFY_DELAY_MS = 30 * 1000;
/** Reminders go to at most this many people (big groups). */
const MAX_REMINDED = 50;

interface TaskItem { id: string; text: string }
interface TaskDone { by: string; at: Timestamp }

export interface TaskListPayload {
  title?: string | null;
  items?: TaskItem[];
  expiresAt?: Timestamp;
}

export function taskListId(chatId: string, messageId: string): string {
  return `${chatId}__${messageId}`;
}

/**
 * Minutes before the end when the people it is for are reminded (0: time is
 * up, the creator gets the summary). Half way, an hour and 15 minutes
 * before, whichever fit in the time it runs.
 */
export function taskNoticeMinutes(durationMin: number): number[] {
  const half = Math.round(durationMin / 2);
  const all = [half >= 30 ? half : -1, 60, 15, 0].filter((m) => m >= 0 && m < durationMin);
  return [...new Set(all)].sort((a, b) => b - a);
}

/** "cake, socks and 3 more" */
function names(list: string[], max = 5): string {
  if (list.length <= max) {
    return list.length <= 1 ? (list[0] ?? '') : `${list.slice(0, -1).join(', ')} and ${list[list.length - 1]}`;
  }
  return `${list.slice(0, max).join(', ')} and ${list.length - max} more`;
}

/** Called by onMessageCreated for a new task list (not its update notes). */
export async function registerTaskList(
  chatId: string,
  messageId: string,
  senderId: string,
  tasks: TaskListPayload,
  createdAt: Timestamp,
  members: string[],
): Promise<void> {
  if (!tasks.expiresAt) return;
  const exp = tasks.expiresAt.toMillis();
  const minutes = taskNoticeMinutes(Math.round((exp - createdAt.toMillis()) / 60000));
  await db.collection(TASK_LISTS).doc(taskListId(chatId, messageId)).set({
    chatId,
    messageId,
    createdBy: senderId,
    title: tasks.title ?? 'Tasks',
    expiresAt: tasks.expiresAt,
    members,
    noticeMinutes: minutes,
    noticesSent: [],
    nextNoticeAt: Timestamp.fromMillis(exp - (minutes[0] ?? 0) * 60000),
    createdAt: FieldValue.serverTimestamp(),
  });
}

const toggleSchema = z.object({
  chatId: idSchema,
  messageId: idSchema,
  itemId: z.string().min(1).max(32).regex(/^[A-Za-z0-9_-]+$/),
  done: z.boolean(),
}).strict();

/** Tick or untick one item. Any member may, until the list ends. */
export const toggleTask = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const { chatId, messageId, itemId, done } = parse(toggleSchema, request.data);
  const chat = await db.collection('chats').doc(chatId).get();
  if (!chat.exists || !((chat.get('members') as string[] | undefined) ?? []).includes(uid)) {
    throw new HttpsError('permission-denied', 'Not your chat');
  }
  const msgRef = db.collection('chats').doc(chatId).collection('messages').doc(messageId);
  const listRef = db.collection(TASK_LISTS).doc(taskListId(chatId, messageId));
  await db.runTransaction(async (tx) => {
    const [msg, list] = await Promise.all([tx.get(msgRef), tx.get(listRef)]);
    if (!msg.exists || msg.get('type') !== 'tasks' || msg.get('subtype') || msg.get('deletedForEveryone') === true) {
      throw new HttpsError('not-found', 'Task list not found');
    }
    const exp = msg.get('tasks.expiresAt') as Timestamp | undefined;
    if (!exp || exp.toMillis() <= Date.now()) throw new HttpsError('failed-precondition', 'This task list has ended');
    const items = (msg.get('tasks.items') as TaskItem[] | undefined) ?? [];
    if (!items.some((i) => i.id === itemId)) throw new HttpsError('not-found', 'Task not found');
    const current = ((msg.get('taskDone') ?? {}) as Record<string, TaskDone>)[itemId];
    if (done === !!current) return; // already so
    tx.update(msgRef, { [`taskDone.${itemId}`]: done ? { by: uid, at: Timestamp.now() } : FieldValue.delete() });
    if (!list.exists) return;
    const by = done ? uid : current!.by;
    const update: Record<string, unknown> = {
      [`pending.${by}`]: done ? FieldValue.arrayUnion(itemId) : FieldValue.arrayRemove(itemId),
    };
    if (done && !list.get('notifyAt')) update.notifyAt = Timestamp.fromMillis(Date.now() + NOTIFY_DELAY_MS);
    tx.update(listRef, update);
  });
  return { ok: true };
});

type PostCard = (uid: string, card: Record<string, unknown>, text: string) => Promise<void>;

/**
 * Run every minute by calendarReminders:
 * - progress: one note per person in the chat for what they ticked
 *   ("✅ Completed cake, socks · 2/7 done (29%)"), sent as them so the push
 *   and the name follow each phone's contacts;
 * - reminders: ChitChat Calendar cards to the people the list is for with
 *   what is done and what is left, and the summary to the creator at the end.
 */
export async function runTaskJobs(now: number, postCard: PostCard): Promise<void> {
  const due = Timestamp.fromMillis(now);
  let notes = 0;
  let reminders = 0;

  // ── Progress notes ──
  const toNotify = await db.collection(TASK_LISTS).where('notifyAt', '<=', due).limit(100).get();
  for (const doc of toNotify.docs) {
    try {
      const claimed = await db.runTransaction(async (tx) => {
        const list = await tx.get(doc.ref);
        const at = list.get('notifyAt') as Timestamp | undefined;
        if (!list.exists || !at || at.toMillis() > now) return null;
        const msgRef = db.collection('chats').doc(list.get('chatId') as string).collection('messages').doc(list.get('messageId') as string);
        const msg = await tx.get(msgRef);
        tx.update(doc.ref, { pending: FieldValue.delete(), notifyAt: FieldValue.delete() });
        if (!msg.exists || msg.get('deletedForEveryone') === true) return null;
        return { list: list.data()!, msg: msg.data()! };
      });
      if (!claimed) continue;
      const items = ((claimed.msg.tasks?.items as TaskItem[] | undefined) ?? []);
      const doneMap = (claimed.msg.taskDone ?? {}) as Record<string, TaskDone>;
      const total = items.length;
      const doneCount = items.filter((i) => doneMap[i.id]).length;
      const pct = total ? Math.round((doneCount / total) * 100) : 0;
      const pending = (claimed.list.pending ?? {}) as Record<string, string[]>;
      const chatId = claimed.list.chatId as string;
      const messageId = claimed.list.messageId as string;
      for (const [by, ids] of Object.entries(pending)) {
        // Only what is still ticked by them (they may have unticked since).
        const ticked = items.filter((i) => ids.includes(i.id) && doneMap[i.id]?.by === by).map((i) => i.text);
        if (ticked.length === 0) continue;
        const all = doneCount === total;
        await db.collection('chats').doc(chatId).collection('messages').add({
          senderId: by,
          type: 'tasks',
          subtype: 'update',
          text: `✅ Completed ${names(ticked)} · ${doneCount}/${total} done (${pct}%)${all ? ' 🎉' : ''}`,
          taskRef: { messageId, title: claimed.list.title ?? 'Tasks', items: ticked.slice(0, 20), done: doneCount, total },
          createdAt: FieldValue.serverTimestamp(),
          deliveredTo: {},
          readBy: {},
          reactions: {},
        });
        notes++;
      }
    } catch (err) {
      log.warn('task note failed', { id: doc.id, err: String(err) });
    }
  }

  // ── Reminders before the end ──
  const toRemind = await db.collection(TASK_LISTS).where('nextNoticeAt', '<=', due).limit(100).get();
  for (const doc of toRemind.docs) {
    try {
      const claimed = await db.runTransaction(async (tx) => {
        const list = await tx.get(doc.ref);
        const next = list.get('nextNoticeAt') as Timestamp | undefined;
        if (!list.exists || !next || next.toMillis() > now) return null;
        const exp = (list.get('expiresAt') as Timestamp).toMillis();
        const p = plan(exp, (list.get('noticesSent') as number[] | undefined) ?? [], now, (list.get('noticeMinutes') as number[] | undefined) ?? [0]);
        tx.update(doc.ref, { noticesSent: p.sent, nextNoticeAt: p.next ?? FieldValue.delete() });
        // Long past (the job was off): just close it.
        if (p.send === null || exp < now - 10 * 60000) return null;
        return { list: list.data()!, exp, send: p.send };
      });
      if (!claimed) continue;
      const { list, exp, send } = claimed;
      const chatId = list.chatId as string;
      const msg = await db.collection('chats').doc(chatId).collection('messages').doc(list.messageId as string).get();
      if (!msg.exists || msg.get('deletedForEveryone') === true) continue;
      const items = (msg.get('tasks.items') as TaskItem[] | undefined) ?? [];
      const doneMap = (msg.get('taskDone') ?? {}) as Record<string, TaskDone>;
      const doneItems = items.filter((i) => doneMap[i.id]).map((i) => i.text);
      const leftItems = items.filter((i) => !doneMap[i.id]).map((i) => i.text);
      const total = items.length;
      const pct = total ? Math.round((doneItems.length / total) * 100) : 0;
      const title = (list.title as string | undefined) ?? 'Tasks';
      const createdBy = list.createdBy as string;
      const members = ((list.members as string[] | undefined) ?? []).filter((m) => m !== 'chitchat_calendar');
      // Before the end: the people it is for, while something is left. In
      // your own chat that is you. At the end: the creator's summary.
      let people: string[];
      if (send > 0) {
        if (leftItems.length === 0) continue;
        const others = members.filter((m) => m !== createdBy);
        people = (others.length ? others : [createdBy]).slice(0, MAX_REMINDED);
      } else {
        people = [createdBy];
      }
      const card = {
        kind: 'tasks', title, startsAt: exp, endsAt: exp, minutes: send,
        chatId, messageId: list.messageId, createdBy,
        done: doneItems.length, total, doneItems: doneItems.slice(0, 20), leftItems: leftItems.slice(0, 20),
      };
      const text = send > 0
        ? `📝 "${title}": ${leftItems.length} of ${total} left · ends ${inLabel(exp, now)}`
        : `🔔 Time's up: "${title}" · ${doneItems.length}/${total} done (${pct}%)`;
      await Promise.all(people.map((u) => postCard(u, card, text).catch((err) => log.warn('task reminder failed', { err: String(err) }))));
      reminders += people.length;
    } catch (err) {
      log.warn('task reminder failed', { id: doc.id, err: String(err) });
    }
  }
  if (notes || reminders) log.info('task jobs', { notes, reminders });
}
