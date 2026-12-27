// ─── ChitChat Business plans ─────────────────────────────────────────────────
// users/{uid}/private/plan: { plan, period, status, demo, startedAt, renewsAt }.
// Written here only (firestore.rules). Payments are not connected yet: the
// plan is switched on as a demo. When App Store / Google Play subscriptions
// arrive, setBusinessPlan is replaced by the receipt check that writes the
// same document, and nothing else changes.
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { z } from 'zod';
import { db } from '../config/firebase_admin';
import { REGION } from '../config/environment';
import { parse, requirePrimaryDevice, requireUid } from '../utils/validators';
import { log } from '../utils/logger';

export type PlanId = 'starter' | 'growth' | 'team';

/** What each plan allows. Agents are on top of the owner. */
export const PLANS: Record<PlanId, { agents: number; backupBytes: number }> = {
  starter: { agents: 1, backupBytes: 0 },
  growth: { agents: 5, backupBytes: 10 * 1024 ** 3 },
  team: { agents: 25, backupBytes: 100 * 1024 ** 3 },
};

/** The active plan of [uid] (starter when none or lapsed). */
export async function planOf(uid: string): Promise<PlanId> {
  const snap = await db.doc(`users/${uid}/private/plan`).get();
  const plan = snap.get('plan') as PlanId | undefined;
  const renews = snap.get('renewsAt') as Timestamp | undefined;
  if (!plan || !(plan in PLANS) || snap.get('status') !== 'active') return 'starter';
  if (renews && renews.toMillis() < Date.now()) return 'starter';
  return plan;
}

const setSchema = z.object({
  plan: z.enum(['starter', 'growth', 'team']),
  period: z.enum(['monthly', 'annual']).default('monthly'),
}).strict();

/** Choose a plan (demo: no charge). Business app sessions only. */
export const setBusinessPlan = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  if (request.auth?.token.app !== 'business') {
    throw new HttpsError('failed-precondition', 'Plans are part of ChitChat Business');
  }
  const input = parse(setSchema, request.data);
  const ref = db.doc(`users/${uid}/private/plan`);
  if (input.plan === 'starter') {
    await ref.set({ plan: 'starter', status: 'active', demo: true, period: null, renewsAt: null, updatedAt: FieldValue.serverTimestamp() }, { merge: true });
    log.info('plan set', { plan: 'starter' });
    return { plan: 'starter' };
  }
  const days = input.period === 'annual' ? 365 : 30;
  await ref.set({
    plan: input.plan,
    period: input.period,
    status: 'active',
    demo: true,
    startedAt: FieldValue.serverTimestamp(),
    renewsAt: Timestamp.fromMillis(Date.now() + days * 24 * 3600 * 1000),
    updatedAt: FieldValue.serverTimestamp(),
  });
  log.info('plan set', { plan: input.plan, period: input.period });
  return { plan: input.plan };
});
