// ─── Who may see my last seen and online ─────────────────────────────────────
// Presence is in the Realtime Database (presence/{uid}, lastSeen/{uid}).
// Its rules (database.rules.json) let someone read them only if they are on
// presenceAccess/{uid}, which only these functions write, from Settings >
// Privacy > Last seen & online (users/{uid}/private/settings.privacy):
//   lastSeen: Everyone | Contacts | Nobody, lastSeenExcept: [uid] (with Contacts)
//   online:   Everyone | SameAsLastSeen
// "Contacts" are the people the user has chatted with (users/{uid}/peers),
// as for calls and groups. Blocked people never see either.
//
// presenceAccess/{uid} = {
//   seen:    { all: true } | { <viewerUid>: true, ... }
//   online:  { all: true } | { <viewerUid>: true, ... }
//   blocked: { <uid>: true, ... }
//   v:       when it was built (also: it exists, so the old open rule is off)
// }
import { onCall } from 'firebase-functions/v2/https';
import { onDocumentCreated, onDocumentWritten } from 'firebase-functions/v2/firestore';
import { db, rtdb } from '../config/firebase_admin';
import { FIRESTORE_DATABASE_ID, REGION } from '../config/environment';
import { requireUid } from '../utils/validators';
import { log } from '../utils/logger';

/** Contacts beyond this are not listed (the access list stays small). */
const MAX_LISTED = 5000;

interface PresencePrivacy {
  lastSeen: 'Everyone' | 'Contacts' | 'Nobody';
  except: string[];
  onlineSame: boolean;
}

async function privacyOf(uid: string): Promise<PresencePrivacy> {
  const s = await db.doc(`users/${uid}/private/settings`).get();
  const p = (s.get('privacy') ?? {}) as Record<string, unknown>;
  const lastSeen = p.lastSeen === 'Everyone' || p.lastSeen === 'Nobody' ? p.lastSeen : 'Contacts';
  return {
    lastSeen,
    except: Array.isArray(p.lastSeenExcept) ? (p.lastSeenExcept as string[]) : [],
    onlineSame: p.online === 'SameAsLastSeen',
  };
}

const flag = (uids: Iterable<string>): Record<string, true> => {
  const out: Record<string, true> = {};
  for (const u of uids) if (u && !/[.#$/[\]]/.test(u)) out[u] = true;
  return out;
};

/** Rebuild presenceAccess/{uid} from the settings, peers and blocks. */
export async function syncPresenceAccess(uid: string): Promise<void> {
  const [p, peers, blocked] = await Promise.all([
    privacyOf(uid),
    db.collection(`users/${uid}/peers`).select().limit(MAX_LISTED).get(),
    db.collection(`users/${uid}/blocked`).select().limit(MAX_LISTED).get(),
  ]);
  const except = new Set(p.except);
  const contacts = peers.docs.map((d) => d.id).filter((u) => u !== uid && !except.has(u));
  const seen = p.lastSeen === 'Everyone' ? { all: true } : p.lastSeen === 'Contacts' ? flag(contacts) : {};
  const online = p.onlineSame ? seen : { all: true };
  await rtdb().ref(`presenceAccess/${uid}`).set({
    seen,
    online,
    blocked: flag(blocked.docs.map((d) => d.id)),
    v: Date.now(),
  });
}

/** The app asks at sign-in; a list built in the last day is kept. */
export const refreshPresenceAccess = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const v = (await rtdb().ref(`presenceAccess/${uid}/v`).get()).val() as number | null;
  if (v && Date.now() - v < 24 * 3600 * 1000) return { ok: true, fresh: true };
  await syncPresenceAccess(uid);
  return { ok: true };
});

const PRESENCE_KEYS = ['lastSeen', 'lastSeenExcept', 'online'];

/** Settings > Privacy changed: rebuild when it is about presence. */
export const onPrivacySettingsWritten = onDocumentWritten(
  { database: FIRESTORE_DATABASE_ID, document: 'users/{uid}/private/{doc}', region: REGION, retry: false },
  async (event) => {
    if (event.params.doc !== 'settings') return;
    const before = (event.data?.before.get('privacy') ?? {}) as Record<string, unknown>;
    const after = (event.data?.after.get('privacy') ?? {}) as Record<string, unknown>;
    if (event.data?.before.exists && PRESENCE_KEYS.every((k) => JSON.stringify(before[k]) === JSON.stringify(after[k]))) return;
    await syncPresenceAccess(event.params.uid);
  },
);

/** Someone new to chat with: they join "My contacts" (unless excepted). */
export const onPeerAdded = onDocumentCreated(
  { database: FIRESTORE_DATABASE_ID, document: 'users/{uid}/peers/{peer}', region: REGION, retry: false },
  async (event) => {
    const { uid, peer } = event.params;
    if (peer === uid || /[.#$/[\]]/.test(peer)) return;
    const access = rtdb().ref(`presenceAccess/${uid}`);
    if (!(await access.child('v').get()).exists()) return; // built in full at the next sign-in
    const p = await privacyOf(uid);
    if (p.lastSeen !== 'Contacts' || p.except.includes(peer)) return;
    await access.update({ [`seen/${peer}`]: true, ...(p.onlineSame ? { [`online/${peer}`]: true } : {}) });
  },
);

/** Blocking hides my presence from them at once; unblocking shows it again. */
export const onBlockChanged = onDocumentWritten(
  { database: FIRESTORE_DATABASE_ID, document: 'users/{uid}/blocked/{other}', region: REGION, retry: false },
  async (event) => {
    const { uid, other } = event.params;
    if (/[.#$/[\]]/.test(other)) return;
    const access = rtdb().ref(`presenceAccess/${uid}`);
    try {
      // Not built yet: build it all (a lone blocked entry would hide me from everyone).
      if (!(await access.child('v').get()).exists()) return await syncPresenceAccess(uid);
      const ref = access.child(`blocked/${other}`);
      await (event.data?.after.exists ? ref.set(true) : ref.remove());
    } catch (err) {
      log.warn('presence block sync failed', { err: String(err) });
    }
  },
);
