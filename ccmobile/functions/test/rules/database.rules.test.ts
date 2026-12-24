// Realtime Database rules: who may read presence and last seen
// (presenceAccess, kept by functions/src/presence/presence.service.ts).
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterAll, beforeAll, beforeEach, describe, it } from 'vitest';
import { assertFails, assertSucceeds, initializeTestEnvironment, type RulesTestEnvironment } from '@firebase/rules-unit-testing';
import { get, ref, remove, serverTimestamp, set } from 'firebase/database';

let env: RulesTestEnvironment;

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-chitchat-rtdb',
    database: { rules: readFileSync(resolve(__dirname, '../../../database.rules.json'), 'utf8'), host: '127.0.0.1', port: 9000 },
  });
});
afterAll(async () => env?.cleanup());
beforeEach(async () => {
  await env.clearDatabase();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.database();
    await set(ref(db, 'presence/alice'), { online: true, hb: Date.now() });
    await set(ref(db, 'lastSeen/alice'), { at: Date.now() });
    await set(ref(db, 'activeChat/alice'), 'c1');
  });
});

const as = (uid: string) => env.authenticatedContext(uid).database();

describe('presence privacy', () => {
  it('old accounts without an access list stay readable (as before)', async () => {
    await assertSucceeds(get(ref(as('bob'), 'presence/alice')));
    await assertSucceeds(get(ref(as('bob'), 'lastSeen/alice')));
  });
  it('the chat on screen is never readable by others', async () => {
    await assertFails(get(ref(as('bob'), 'activeChat/alice')));
  });
  it('last seen for contacts only; online for everyone', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await set(ref(ctx.database(), 'presenceAccess/alice'), { seen: { bob: true }, online: { all: true }, v: 1 });
    });
    await assertSucceeds(get(ref(as('bob'), 'lastSeen/alice')));
    await assertFails(get(ref(as('eve'), 'lastSeen/alice')));
    await assertSucceeds(get(ref(as('eve'), 'presence/alice')));
    await assertSucceeds(get(ref(as('alice'), 'lastSeen/alice')));
  });
  it('nobody, and online same as last seen: hidden from everyone but me', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await set(ref(ctx.database(), 'presenceAccess/alice'), { v: 1 });
    });
    await assertFails(get(ref(as('bob'), 'presence/alice')));
    await assertFails(get(ref(as('bob'), 'lastSeen/alice')));
    await assertSucceeds(get(ref(as('alice'), 'presence/alice')));
  });
  it('blocked people see nothing, even with Everyone', async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await set(ref(ctx.database(), 'presenceAccess/alice'), { seen: { all: true }, online: { all: true }, blocked: { eve: true }, v: 1 });
    });
    await assertFails(get(ref(as('eve'), 'presence/alice')));
    await assertFails(get(ref(as('eve'), 'lastSeen/alice')));
    await assertSucceeds(get(ref(as('bob'), 'presence/alice')));
  });
  it('only the functions write the access list; only I write my presence', async () => {
    await assertFails(set(ref(as('alice'), 'presenceAccess/alice'), { seen: { all: true }, v: 1 }));
    await assertFails(set(ref(as('bob'), 'presence/alice'), { online: false }));
    await assertSucceeds(set(ref(as('alice'), 'presence/alice'), { online: true, hb: serverTimestamp() }));
    await assertFails(set(ref(as('alice'), 'presence/alice'), { online: true, hb: Date.now() + 3600_000 }));
    await assertSucceeds(remove(ref(as('alice'), 'activeChat/alice')));
  });
});
