// ─── Team (multi-agent) dashboard ────────────────────────────────────────────
// Port of the React Native Node API (react-native/server/src/db/repositories/
// businesses.ts and http/routes/features.ts "Multi-agent business dashboard").
//
//   businesses/{businessId}             name, ownerId, plan, settings, rosterVersion
//   businesses/{businessId}/members/{uid}
//       role owner|admin|agent, status provisioned|active|disabled|removed,
//       firstName, surname, displayName, phoneNumber, agentStatus,
//       faceEnrollmentStatus, faceEnrolledAt, faceReceiptJti,
//       biometricConsentAt, addedBy, addedAt
//   memberships/{uid}                   the one business a person belongs to
//                                       (businessId, role, status, names)
//
// Everything is written here; the app reads the dashboard through
// getTeamDashboard and only listens to businesses/{id}.rosterVersion (and its
// own memberships row) to know when to reload.
//
// Agent face enrollment is the RN administrator-assisted flow: a manager adds
// the agent (with their in-person consent), this module creates the agent's
// phone account and mints a short-lived grant, the manager's phone sends the
// agent's face feature to Django /api/face/admin-register/ with that grant, and
// Django's signed receipt is what marks the agent enrolled and active. The
// grant/receipt format matches react-native/server/src/security/
// agentFaceEnrollment.ts and face_recognition_feat/accounts/agent_enrollment.py
// exactly, with the same shared AGENT_FACE_ENROLLMENT_SECRET.
//
// The agent then signs in on their own phone like anyone else: SMS code, then
// the face check against the face their manager enrolled.
import { createHmac, randomUUID, timingSafeEqual } from 'node:crypto';
import { onCall, HttpsError } from 'firebase-functions/v2/https';
import { FieldValue, Timestamp, type DocumentSnapshot, type Transaction } from 'firebase-admin/firestore';
import { z } from 'zod';
import { auth, db } from '../config/firebase_admin';
import { AGENT_FACE_ENROLLMENT_SECRET, OTP_ALLOWED_REGIONS, REGION } from '../config/environment';
import { consumeRateLimit } from '../security/security.service';
import { normalizePhone, parse, requirePrimaryDevice, requireUid } from '../utils/validators';
import { log, maskPhone } from '../utils/logger';
import { PLANS, planOf } from './plans.service';

export type MemberRole = 'owner' | 'admin' | 'agent';
export type MemberStatus = 'provisioned' | 'active' | 'disabled' | 'removed';
export type AgentAvailability = 'available' | 'busy' | 'away';
type FaceStatus = 'not_started' | 'pending' | 'enrolled' | 'failed';

const LIVE_STATUSES: MemberStatus[] = ['provisioned', 'active'];
const ROLE_ORDER: Record<MemberRole, number> = { owner: 0, admin: 1, agent: 2 };

const businesses = () => db.collection('businesses');
const members = (businessId: string) => businesses().doc(businessId).collection('members');
const memberships = () => db.collection('memberships');

// ── Grant / receipt (HMAC, same wire format as the RN Node server) ──────────

const GRANT_PURPOSE = 'admin_assisted_agent_enrollment_grant';
const RECEIPT_PURPOSE = 'admin_assisted_agent_enrollment_complete';
const GRANT_TTL_SECONDS = 10 * 60;

const receiptSchema = z
  .object({
    v: z.literal(1),
    purpose: z.literal(RECEIPT_PURPOSE),
    managerId: z.string().min(1).max(128),
    agentId: z.string().min(1).max(128),
    businessId: z.string().uuid(),
    grantId: z.string().uuid(),
    jti: z.string().uuid(),
    iat: z.number().int().nonnegative(),
    exp: z.number().int().positive(),
  })
  .strict();
export type AgentEnrollmentReceipt = z.infer<typeof receiptSchema>;

function secretValue(): string {
  const secret = AGENT_FACE_ENROLLMENT_SECRET.value();
  if (!secret || Buffer.byteLength(secret, 'utf8') < 32) {
    log.error('AGENT_FACE_ENROLLMENT_SECRET is missing or shorter than 32 bytes');
    throw new HttpsError('failed-precondition', 'Agent face enrollment is not configured');
  }
  return secret;
}

export function mintAgentGrant(
  input: { managerId: string; agentId: string; businessId: string },
  secret: string,
  nowSeconds = Math.floor(Date.now() / 1000),
): { grant: string; expiresAt: string } {
  const payload = {
    v: 1,
    purpose: GRANT_PURPOSE,
    managerId: input.managerId,
    agentId: input.agentId,
    businessId: input.businessId,
    jti: randomUUID(),
    iat: nowSeconds,
    exp: nowSeconds + GRANT_TTL_SECONDS,
  };
  const body = Buffer.from(JSON.stringify(payload), 'utf8').toString('base64url');
  const signature = createHmac('sha256', secret).update(body, 'ascii').digest('base64url');
  return { grant: `${body}.${signature}`, expiresAt: new Date(payload.exp * 1000).toISOString() };
}

/** Django's completion receipt. Every failure looks the same to the caller. */
export function verifyAgentReceipt(
  token: string,
  secret: string,
  nowSeconds = Math.floor(Date.now() / 1000),
): AgentEnrollmentReceipt {
  const denied = () => new HttpsError('permission-denied', 'Agent face enrollment could not be confirmed');
  if (token.length > 4096) throw denied();
  const parts = token.split('.');
  if (parts.length !== 2 || !parts[0] || !parts[1]) throw denied();
  const [body, sig] = parts;
  const expected = createHmac('sha256', secret).update(body, 'ascii').digest();
  const given = Buffer.from(sig, 'base64url');
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) throw denied();
  let decoded: unknown;
  try {
    decoded = JSON.parse(Buffer.from(body, 'base64url').toString('utf8'));
  } catch {
    throw denied();
  }
  const parsed = receiptSchema.safeParse(decoded);
  if (!parsed.success) throw denied();
  const p = parsed.data;
  if (p.iat > nowSeconds + 30 || p.exp <= nowSeconds || p.exp <= p.iat || p.exp - p.iat > 900) throw denied();
  return p;
}

// ── Reads ───────────────────────────────────────────────────────────────────

const iso = (v: unknown): string | null => (v instanceof Timestamp ? v.toDate().toISOString() : null);

interface TeamAgent {
  agentId: string;
  firstName: string | null;
  surname: string | null;
  displayName: string;
  phoneNumber: string | null;
  role: MemberRole;
  membershipStatus: MemberStatus;
  agentStatus: AgentAvailability | null;
  faceEnrollmentStatus: FaceStatus;
  faceEnrolledAt: string | null;
  biometricConsentAt: string | null;
  addedAt: string | null;
}

function toAgent(d: DocumentSnapshot, includePhone: boolean): TeamAgent {
  const m = d.data() ?? {};
  const derived = [m.firstName, m.surname].filter(Boolean).join(' ').trim();
  return {
    agentId: d.id,
    firstName: m.firstName ?? null,
    surname: m.surname ?? null,
    displayName: (m.displayName as string | undefined)?.trim() || derived || 'Team member',
    phoneNumber: includePhone ? (m.phoneNumber ?? null) : null,
    role: m.role,
    membershipStatus: m.status,
    agentStatus: m.agentStatus ?? null,
    faceEnrollmentStatus: m.faceEnrollmentStatus ?? 'not_started',
    faceEnrolledAt: iso(m.faceEnrolledAt),
    biometricConsentAt: iso(m.biometricConsentAt),
    addedAt: iso(m.addedAt),
  };
}

const canManage = (m: DocumentSnapshot | undefined) =>
  !!m?.exists && m.get('status') === 'active' && ['owner', 'admin'].includes(m.get('role'));

async function requireManager(tx: Transaction | null, businessId: string, uid: string): Promise<DocumentSnapshot> {
  const ref = members(businessId).doc(uid);
  const snap = tx ? await tx.get(ref) : await ref.get();
  if (!canManage(snap)) throw new HttpsError('permission-denied', 'Only an active business owner or admin can manage agents');
  return snap;
}

/** The roster changed: members' apps reload their dashboard. */
const bump = (tx: Transaction, businessId: string) =>
  tx.update(businesses().doc(businessId), { rosterVersion: FieldValue.increment(1), updatedAt: FieldValue.serverTimestamp() });

/**
 * A business account with no team gets one the first time it opens the
 * dashboard (RN bootstrapBusinessForOwner). Personal accounts do not.
 */
async function businessFor(uid: string, allowBootstrap: boolean): Promise<string> {
  return db.runTransaction(async (tx) => {
    const mine = await tx.get(memberships().doc(uid));
    if (mine.exists && LIVE_STATUSES.includes(mine.get('status'))) return mine.get('businessId') as string;
    const user = await tx.get(db.collection('users').doc(uid));
    // verifyOtp sets accountType='business' and registeredApp='business' on
    // every Business app sign-in, so by the time the user reaches this call
    // their document is up-to-date. We also accept registeredApp as a fallback
    // for the rare case where the update hasn't propagated yet.
    const isBusinessUser =
      user.exists && (
        user.get('accountType') === 'business' ||
        user.get('registeredApp') === 'business' ||
        user.get('activeApp') === 'business'
      );
    if (!allowBootstrap || !isBusinessUser) {
      throw new HttpsError('failed-precondition', 'You are not part of a business team');
    }
    const businessId = randomUUID();
    const name = (user.get('business.name') as string | undefined)?.trim() || (user.get('displayName') as string | undefined)?.trim() || 'My Business';
    tx.set(businesses().doc(businessId), {
      name,
      ownerId: uid,
      plan: 'free',
      settings: { autoAssign: false, routingStrategy: 'manual' },
      rosterVersion: 0,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    tx.set(members(businessId).doc(uid), {
      role: 'owner',
      status: 'active',
      displayName: user.get('displayName') ?? name,
      firstName: user.get('firstName') ?? null,
      surname: user.get('lastName') ?? null,
      phoneNumber: user.get('phoneNumber') ?? null,
      agentStatus: null,
      faceEnrollmentStatus: 'not_started',
      addedBy: uid,
      addedAt: FieldValue.serverTimestamp(),
    });
    tx.set(memberships().doc(uid), {
      businessId,
      role: 'owner',
      status: 'active',
      businessName: name,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return businessId;
  });
}

async function countOf(path: string): Promise<number> {
  try {
    return (await db.collection(path).count().get()).data().count;
  } catch {
    return 0;
  }
}

export const getTeamDashboard = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  const companion = request.auth?.token?.companion === true;
  // A linked device (e.g. the web) acts as the owner, so it may create the
  // owner's team too; only a business account gets one.
  const businessId = await businessFor(uid, true);
  const [business, viewer, roster] = await Promise.all([
    businesses().doc(businessId).get(),
    members(businessId).doc(uid).get(),
    members(businessId).where('status', 'in', LIVE_STATUSES).get(),
  ]);
  if (!business.exists) throw new HttpsError('not-found', 'Business not found');
  if (!viewer.exists || !LIVE_STATUSES.includes(viewer.get('status'))) {
    throw new HttpsError('permission-denied', 'You are not an active business member');
  }
  const ownerId = business.get('ownerId') as string;
  const owner = await db.collection('users').doc(ownerId).get();
  const manager = canManage(viewer);

  const sorted = [...roster.docs].sort((a, b) =>
    (ROLE_ORDER[a.get('role') as MemberRole] ?? 9) - (ROLE_ORDER[b.get('role') as MemberRole] ?? 9) ||
    String(a.get('displayName') ?? '').localeCompare(String(b.get('displayName') ?? ''), undefined, { sensitivity: 'base' }));
  const all = sorted.map((d) => toAgent(d, manager || d.id === uid));
  // Managers get the roster; an agent's dashboard is personal (RN): company
  // context and their own row, never peers' names, status or numbers.
  const agents = manager ? all : all.filter((a) => a.agentId === uid);
  const staff = manager ? all.filter((a) => a.role !== 'owner') : [];
  const b = (owner.get('business') ?? {}) as Record<string, unknown>;
  const [catalogItemCount, catalogCollectionCount] = await Promise.all([
    countOf(`users/${ownerId}/catalogItems`),
    countOf(`users/${ownerId}/catalogCollections`),
  ]);

  return {
    dashboard: {
      business: {
        businessId,
        name: business.get('name'),
        ownerId,
        plan: business.get('plan') ?? 'free',
        createdAt: iso(business.get('createdAt')),
        settings: business.get('settings') ?? { autoAssign: false, routingStrategy: 'manual' },
      },
      company: {
        businessName: (b.name as string | undefined) || (owner.get('displayName') as string | undefined) || business.get('name'),
        ownerDisplayName: owner.get('displayName') ?? null,
        industry: (b.industry as string | undefined) ?? null,
        about: owner.get('about') ?? null,
        email: (b.email as string | undefined) ?? null,
        website: (b.website as string | undefined) ?? null,
        address: (b.address as Record<string, string> | undefined) ?? null,
        workSchedule: (b.workSchedule as Record<string, unknown> | undefined) ?? null,
        catalogItemCount,
        catalogCollectionCount,
      },
      viewer: {
        agentId: uid,
        role: viewer.get('role'),
        membershipStatus: viewer.get('status'),
        agentStatus: viewer.get('agentStatus') ?? null,
        canManageAgents: manager && !companion,
        // Owners/admins see the team on any device; adding agents (an
        // in-person face scan) stays on their primary phone.
        canViewTeam: manager,
      },
      agents,
      summary: {
        totalAgents: staff.length,
        activeAgents: staff.filter((a) => a.membershipStatus === 'active').length,
        availableAgents: staff.filter((a) => a.agentStatus === 'available').length,
        enrolledAgents: staff.filter((a) => a.faceEnrollmentStatus === 'enrolled').length,
      },
    },
  };
});

// ── Adding an agent ─────────────────────────────────────────────────────────

const addSchema = z.object({
  businessId: z.string().uuid(),
  firstName: z.string().trim().min(1).max(60),
  surname: z.string().trim().min(1).max(60),
  phoneNumber: z.string().min(6).max(32),
  /** The manager confirms the agent is present and agreed to face enrollment. */
  consentConfirmed: z.literal(true),
}).strict();

export const addBusinessAgent = onCall(
  { region: REGION, secrets: [AGENT_FACE_ENROLLMENT_SECRET] },
  async (request) => {
    const managerId = await requireUid(request);
    requirePrimaryDevice(request);
    const input = parse(addSchema, request.data);
    const secret = secretValue();
    // Before any Auth side effect: only an active manager gets this far.
    await requireManager(null, input.businessId, managerId);
    await consumeRateLimit(`agentAdd:${managerId}`, 30, 3600);
    const { e164, region } = normalizePhone(input.phoneNumber);
    const allowed = OTP_ALLOWED_REGIONS.value().split(',').map((r) => r.trim().toUpperCase());
    if (!region || !allowed.includes(region)) {
      // The agent signs in with an SMS code; that must work for this number.
      throw new HttpsError('failed-precondition', 'Sign-in codes cannot be sent to this country yet');
    }
    const displayName = `${input.firstName} ${input.surname}`.trim();

    // The agent's own phone identity: the same uid verifyOtp will find when
    // they sign in with this number.
    let agentId: string;
    let created = false;
    try {
      agentId = (await auth.getUserByPhoneNumber(e164)).uid;
    } catch (err) {
      if ((err as { code?: string }).code !== 'auth/user-not-found') throw err;
      agentId = (await auth.createUser({ phoneNumber: e164, displayName })).uid;
      created = true;
    }

    try {
      const agent = await db.runTransaction(async (tx) => {
        await requireManager(tx, input.businessId, managerId);
        const business = await tx.get(businesses().doc(input.businessId));
        if (!business.exists) throw new HttpsError('not-found', 'Business not found');
        if (business.get('ownerId') === agentId) {
          throw new HttpsError('already-exists', 'The business owner is already on the team');
        }
        const [existing, index, profile, memberSnap] = await Promise.all([
          tx.get(memberships().doc(agentId)),
          tx.get(db.collection('phoneIndex').doc(e164)),
          tx.get(db.collection('users').doc(agentId)),
          tx.get(members(input.businessId).doc(agentId)),
        ]);
        if (index.exists && index.get('uid') !== agentId) {
          throw new HttpsError('already-exists', 'This phone is linked to another account');
        }
        if (profile.exists && profile.get('identityVerified') === false) {
          throw new HttpsError('failed-precondition', 'A reported or unverified account cannot be enrolled by a manager');
        }
        if (existing.exists && LIVE_STATUSES.includes(existing.get('status'))) {
          throw new HttpsError(
            'already-exists',
            existing.get('businessId') === input.businessId
              ? 'This phone number is already registered to an agent on your team'
              : 'This person already belongs to another business team',
          );
        }
        // The owner's plan sets how many agents the team may have.
        const ownerId = business.get('ownerId') as string;
        const plan = await planOf(ownerId);
        const live = await tx.get(members(input.businessId).where('status', 'in', LIVE_STATUSES));
        const agents = live.docs.filter((d) => d.id !== ownerId && d.id !== agentId && d.get('role') !== 'owner').length;
        if (agents >= PLANS[plan].agents) {
          const limit = PLANS[plan].agents;
          throw new HttpsError(
            'resource-exhausted',
            `Your plan includes ${limit === 1 ? '1 agent' : `${limit} agents`}. Upgrade in Settings > Plans to add more.`,
            { code: 'PLAN_AGENT_LIMIT', plan, limit },
          );
        }
        const wasEnrolled = memberSnap.get('faceEnrollmentStatus') === 'enrolled';
        tx.set(members(input.businessId).doc(agentId), {
          role: 'agent',
          status: 'provisioned',
          firstName: input.firstName,
          surname: input.surname,
          displayName: profile.get('displayName') || displayName,
          phoneNumber: e164,
          agentStatus: null,
          faceEnrollmentStatus: wasEnrolled ? 'enrolled' : 'pending',
          faceEnrolledAt: memberSnap.get('faceEnrolledAt') ?? null,
          faceReceiptJti: memberSnap.get('faceReceiptJti') ?? null,
          biometricConsentAt: FieldValue.serverTimestamp(),
          addedBy: managerId,
          addedAt: FieldValue.serverTimestamp(),
        });
        tx.set(memberships().doc(agentId), {
          businessId: input.businessId,
          role: 'agent',
          status: 'provisioned',
          businessName: business.get('name'),
          firstName: input.firstName,
          surname: input.surname,
          updatedAt: FieldValue.serverTimestamp(),
        });
        bump(tx, input.businessId);
        return {
          agentId,
          firstName: input.firstName,
          surname: input.surname,
          displayName: profile.get('displayName') || displayName,
          phoneNumber: e164,
          role: 'agent' as const,
          membershipStatus: 'provisioned' as const,
          agentStatus: null,
          faceEnrollmentStatus: (wasEnrolled ? 'enrolled' : 'pending') as FaceStatus,
          faceEnrolledAt: null,
          biometricConsentAt: new Date().toISOString(),
          addedAt: new Date().toISOString(),
        };
      });
      const minted = mintAgentGrant({ managerId, agentId, businessId: input.businessId }, secret);
      log.info('agent provisioned', { businessId: input.businessId, phone: maskPhone(e164), created });
      return {
        agent,
        enrollmentGrant: minted.grant,
        enrollmentGrantExpiresAt: minted.expiresAt,
        firebaseAccountCreated: created,
        requiresPhoneSignIn: true,
      };
    } catch (err) {
      // Undo only an Auth account this request created; never an existing one.
      if (created) await auth.deleteUser(agentId).catch((e) => log.warn('agent auth cleanup failed', { err: String(e) }));
      throw err;
    }
  },
);

const agentRefSchema = z.object({ businessId: z.string().uuid(), agentId: z.string().min(1).max(128) }).strict();

/** A fresh one-time grant after a failed capture or upload (RN face-enrollment-grant). */
export const requestAgentFaceGrant = onCall(
  { region: REGION, secrets: [AGENT_FACE_ENROLLMENT_SECRET] },
  async (request) => {
    const managerId = await requireUid(request);
    requirePrimaryDevice(request);
    const { businessId, agentId } = parse(agentRefSchema, request.data);
    const secret = secretValue();
    await requireManager(null, businessId, managerId);
    const [member, profile] = await Promise.all([
      members(businessId).doc(agentId).get(),
      db.collection('users').doc(agentId).get(),
    ]);
    if (!member.exists || member.get('status') === 'removed') throw new HttpsError('not-found', 'Agent not found');
    if (member.get('faceEnrollmentStatus') === 'enrolled') {
      throw new HttpsError('already-exists', 'This agent already has a face reference');
    }
    if (!member.get('biometricConsentAt')) throw new HttpsError('failed-precondition', 'Biometric consent is required');
    if (profile.exists && profile.get('identityVerified') === false) {
      throw new HttpsError('failed-precondition', 'A reported or unverified account cannot be enrolled by a manager');
    }
    const minted = mintAgentGrant({ managerId, agentId, businessId }, secret);
    return { agent: toAgent(member, true), enrollmentGrant: minted.grant, enrollmentGrantExpiresAt: minted.expiresAt };
  },
);

const completeSchema = z.object({
  businessId: z.string().uuid(),
  agentId: z.string().min(1).max(128),
  receipt: z.string().min(10).max(4096),
}).strict();

/** Accepted only with Django's signed receipt (RN face-enrollment-complete). */
export const completeAgentFaceEnrollment = onCall(
  { region: REGION, secrets: [AGENT_FACE_ENROLLMENT_SECRET] },
  async (request) => {
    const managerId = await requireUid(request);
    requirePrimaryDevice(request);
    const input = parse(completeSchema, request.data);
    const proof = verifyAgentReceipt(input.receipt, secretValue());
    if (proof.managerId !== managerId || proof.businessId !== input.businessId || proof.agentId !== input.agentId) {
      throw new HttpsError('permission-denied', 'Agent face enrollment could not be confirmed');
    }
    const agent = await db.runTransaction(async (tx) => {
      await requireManager(tx, input.businessId, managerId);
      const ref = members(input.businessId).doc(input.agentId);
      const member = await tx.get(ref);
      if (!member.exists || member.get('status') === 'removed') throw new HttpsError('not-found', 'Agent not found');
      const used = member.get('faceReceiptJti') as string | null | undefined;
      if (used && used !== proof.jti) {
        // Already completed with another receipt: report the current state.
        if (member.get('faceEnrollmentStatus') === 'enrolled') return toAgent(member, true);
        throw new HttpsError('permission-denied', 'Enrollment receipt was already used');
      }
      const activate = member.get('role') === 'agent' && member.get('status') === 'provisioned';
      tx.update(ref, {
        faceEnrollmentStatus: 'enrolled',
        faceEnrolledAt: member.get('faceEnrolledAt') ?? FieldValue.serverTimestamp(),
        faceReceiptJti: proof.jti,
        ...(activate ? { status: 'active' } : {}),
      });
      if (activate) {
        tx.set(memberships().doc(input.agentId), { status: 'active', updatedAt: FieldValue.serverTimestamp() }, { merge: true });
      }
      bump(tx, input.businessId);
      return {
        ...toAgent(member, true),
        faceEnrollmentStatus: 'enrolled' as const,
        membershipStatus: (activate ? 'active' : member.get('status')) as MemberStatus,
      };
    });
    log.info('agent face enrolled', { businessId: input.businessId });
    return { agent };
  },
);

const statusSchema = z.object({
  businessId: z.string().uuid(),
  status: z.enum(['available', 'busy', 'away']).nullable(),
}).strict();

/** Agents set their own availability (RN PUT /businesses/:id/me/agent-status). */
export const setMyAgentStatus = onCall({ region: REGION }, async (request) => {
  const uid = await requireUid(request);
  requirePrimaryDevice(request);
  const { businessId, status } = parse(statusSchema, request.data);
  await db.runTransaction(async (tx) => {
    const ref = members(businessId).doc(uid);
    const me = await tx.get(ref);
    if (!me.exists || me.get('status') !== 'active') {
      throw new HttpsError('failed-precondition', 'Finish face enrollment before setting availability');
    }
    tx.update(ref, { agentStatus: status, agentStatusAt: FieldValue.serverTimestamp() });
    bump(tx, businessId);
  });
  return { ok: true, status };
});
