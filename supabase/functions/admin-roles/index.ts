// AquaSense role management on Supabase Edge Functions (free tier), so the
// Firebase project can stay on the free Spark plan.
//
// The caller sends their Firebase ID token as `Authorization: Bearer ...`.
// This function verifies it against Google's public keys, then uses a
// Firebase service account (Supabase secret) to read and set custom claims
// through the Identity Toolkit REST API, and writes an audit row to RTDB.
//
// Secrets (supabase secrets set ...):
//   FIREBASE_SERVICE_ACCOUNT  the service-account JSON (Firebase console →
//                             Project settings → Service accounts)
//   FIREBASE_DATABASE_URL     e.g. https://<db>.asia-southeast1.firebasedatabase.app
//
// Actions (POST JSON {action, ...}):
//   ensureDefaultRole              any signed-in account; first-open role
//   listUsers                      super admin
//   setRole {uid, role}            super admin
//   verifyEmail {uid}              super admin
import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from 'npm:jose@5';
import {
  checkRoleChange,
  canProvision,
  claimsFor,
  defaultClaims,
  isSuperAdmin,
  parseClaims,
  publicUser,
  roleOf,
} from './roles.js';

const serviceAccount = JSON.parse(Deno.env.get('FIREBASE_SERVICE_ACCOUNT') ?? '{}');
const projectId: string = serviceAccount.project_id ?? '';
const databaseUrl = (Deno.env.get('FIREBASE_DATABASE_URL') ?? '').replace(/\/$/, '');
const identity = `https://identitytoolkit.googleapis.com/v1/projects/${projectId}`;
const firebaseKeys = createRemoteJWKSet(
  new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'),
);

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, content-type, apikey, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

class HttpError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, 'Content-Type': 'application/json' },
  });

let cachedToken: { value: string; expires: number } | null = null;
async function googleToken(): Promise<string> {
  if (cachedToken && cachedToken.expires > Date.now() + 60_000) return cachedToken.value;
  const now = Math.floor(Date.now() / 1000);
  const key = await importPKCS8(serviceAccount.private_key, 'RS256');
  const assertion = await new SignJWT({
    scope: [
      'https://www.googleapis.com/auth/identitytoolkit',
      'https://www.googleapis.com/auth/firebase.database',
      'https://www.googleapis.com/auth/userinfo.email',
      'https://www.googleapis.com/auth/cloud-platform',
    ].join(' '),
  })
    .setProtectedHeader({ alg: 'RS256' })
    .setIssuer(serviceAccount.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!res.ok) throw new HttpError(500, 'Server credentials are not configured.');
  const body = await res.json();
  cachedToken = { value: body.access_token, expires: Date.now() + body.expires_in * 1000 };
  return cachedToken.value;
}

async function google(path: string, init: { method?: string; body?: unknown } = {}) {
  const res = await fetch(`${identity}${path}`, {
    method: init.method ?? 'POST',
    headers: {
      Authorization: `Bearer ${await googleToken()}`,
      'Content-Type': 'application/json',
    },
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
  });
  if (!res.ok) throw new HttpError(502, `Firebase Auth request failed (${res.status}).`);
  return await res.json();
}

async function lookup(uid: string) {
  const body = await google('/accounts:lookup', { body: { localId: [uid] } });
  return body.users?.[0] ?? null;
}

async function setClaims(uid: string, claims: Record<string, unknown>, extra = {}) {
  await google('/accounts:update', {
    body: { localId: uid, customAttributes: JSON.stringify(claims), ...extra },
  });
}

async function audit(entry: Record<string, unknown>) {
  if (!databaseUrl) return;
  await fetch(`${databaseUrl}/admin_audit.json`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${await googleToken()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ ...entry, at: { '.sv': 'timestamp' } }),
  }).catch(() => undefined);
}

async function caller(req: Request) {
  const header = req.headers.get('Authorization') ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) throw new HttpError(401, 'Sign in first.');
  try {
    const { payload } = await jwtVerify(token, firebaseKeys, {
      algorithms: ['RS256'],
      issuer: `https://securetoken.google.com/${projectId}`,
      audience: projectId,
    });
    if (typeof payload.sub !== 'string' || payload.sub.length === 0) throw new Error();
    const account = await lookup(payload.sub);
    if (!canProvision(account)) throw new HttpError(403, 'Account is disabled or unavailable.');
    if (Number(account.validSince ?? 0) > Number(payload.auth_time ?? 0)) {
      throw new HttpError(401, 'Your session was revoked. Sign in again.');
    }
    return payload.sub;
  } catch {
    throw new HttpError(401, 'Your sign-in has expired. Sign in again.');
  }
}

async function requireSuperAdmin(uid: string) {
  // Check current claims, not the (up to 1 h old) token, so a demoted super
  // admin loses access immediately.
  if (!isSuperAdmin(await lookup(uid))) throw new HttpError(403, 'Super admin only.');
}

async function handle(req: Request) {
  if (!projectId || !serviceAccount.private_key) {
    throw new HttpError(500, 'Server credentials are not configured.');
  }
  const uid = await caller(req);
  const body = await req.json().catch(() => ({}));
  switch (body.action) {
    case 'ensureDefaultRole': {
      const me = await lookup(uid);
      if (!me) throw new HttpError(404, 'Account not found.');
      if (!canProvision(me)) throw new HttpError(403, 'Account is disabled.');
      const next = defaultClaims(parseClaims(me.customAttributes));
      if (next) await setClaims(uid, next);
      return { role: roleOf(next ?? parseClaims(me.customAttributes)), changed: Boolean(next) };
    }
    case 'listUsers': {
      await requireSuperAdmin(uid);
      const users = [];
      let pageToken: string | undefined;
      do {
        const q = new URLSearchParams({ maxResults: '1000' });
        if (pageToken) q.set('nextPageToken', pageToken);
        const page = await google(`/accounts:batchGet?${q}`, { method: 'GET' });
        users.push(...(page.users ?? []).map(publicUser));
        pageToken = page.nextPageToken;
      } while (pageToken);
      return { users };
    }
    case 'setRole': {
      await requireSuperAdmin(uid);
      const target = typeof body.uid === 'string' ? await lookup(body.uid) : null;
      const role = typeof body.role === 'string' ? body.role : '';
      const problem = checkRoleChange({ callerUid: uid, target, role });
      if (problem) throw new HttpError(400, problem);
      const before = parseClaims(target.customAttributes);
      // validSince revokes refresh tokens so the next sign-in carries the role.
      await setClaims(target.localId, claimsFor(before, role), {
        validSince: String(Math.floor(Date.now() / 1000)),
      });
      await audit({ action: 'set_role', by: uid, target: target.localId,
        targetEmail: target.email ?? null, from: roleOf(before), to: role });
      return { uid: target.localId, role };
    }
    case 'verifyEmail': {
      await requireSuperAdmin(uid);
      const target = typeof body.uid === 'string' ? await lookup(body.uid) : null;
      if (!target) throw new HttpError(404, 'User not found.');
      await google('/accounts:update', { body: { localId: target.localId, emailVerified: true } });
      await audit({ action: 'verify_email', by: uid, target: target.localId,
        targetEmail: target.email ?? null });
      return { uid: target.localId, emailVerified: true };
    }
    default:
      throw new HttpError(400, 'Unknown action.');
  }
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json(405, { error: 'POST only.' });
  try {
    return json(200, { result: await handle(req) });
  } catch (e) {
    const status = e instanceof HttpError ? e.status : 500;
    const message = e instanceof HttpError ? e.message : 'Unexpected server error.';
    // Raw provider errors can contain request credentials. Log a fixed label.
    if (!(e instanceof HttpError)) console.error('admin-roles request failed');
    return json(status, { error: { message } });
  }
});
