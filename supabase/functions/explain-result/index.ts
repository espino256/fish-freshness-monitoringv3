// "Explain this result": turns an AquaSense classification into a short,
// plain-language note for the student using DeepSeek. The DeepSeek key stays
// here as a Supabase secret and never ships in the app.
//
// Caller sends their Firebase ID token as `Authorization: Bearer ...` and
// JSON {part, prediction, score, threshold, modelVersion, ph?}.
//
// Secrets: DEEPSEEK_API_KEY. The Firebase project id comes from
// FIREBASE_SERVICE_ACCOUNT (already set for admin-roles) or FIREBASE_PROJECT_ID.
import { createRemoteJWKSet, jwtVerify } from 'npm:jose@5';
import { canExplain, makeRateLimiter, parseRequest, SYSTEM_PROMPT, userPrompt } from './prompt.js';

const deepseekKey = Deno.env.get('DEEPSEEK_API_KEY') ?? '';
const projectId: string = Deno.env.get('FIREBASE_PROJECT_ID') ??
  JSON.parse(Deno.env.get('FIREBASE_SERVICE_ACCOUNT') ?? '{}').project_id ?? '';
const firebaseKeys = createRemoteJWKSet(
  new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'),
);
const allow = makeRateLimiter();

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, content-type, apikey, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

class HttpError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

async function caller(req: Request) {
  const header = req.headers.get('Authorization') ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) throw new HttpError(401, 'Sign in first.');
  try {
    const { payload } = await jwtVerify(token, firebaseKeys, {
      issuer: `https://securetoken.google.com/${projectId}`,
      audience: projectId,
    });
    if (typeof payload.sub !== 'string' || !payload.sub) throw new Error();
    return payload as Record<string, unknown> & { sub: string };
  } catch {
    throw new HttpError(401, 'Your sign-in has expired. Sign in again.');
  }
}

async function handle(req: Request) {
  if (!deepseekKey || !projectId) throw new HttpError(500, 'Explanations are not configured on the server.');
  const claims = await caller(req);
  if (!canExplain(claims)) throw new HttpError(403, 'Only verified students and faculty can request explanations.');
  if (!allow(claims.sub)) throw new HttpError(429, 'Too many explanations this hour. Try again later.');
  const parsed = parseRequest(await req.json().catch(() => ({})));
  if (parsed.error) throw new HttpError(400, parsed.error);

  const res = await fetch('https://api.deepseek.com/chat/completions', {
    method: 'POST',
    headers: { Authorization: `Bearer ${deepseekKey}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({
      model: 'deepseek-chat',
      temperature: 0.3,
      max_tokens: 400,
      messages: [
        { role: 'system', content: SYSTEM_PROMPT },
        { role: 'user', content: userPrompt(parsed.value) },
      ],
    }),
    signal: AbortSignal.timeout(40_000),
  }).catch(() => null);
  if (!res) throw new HttpError(504, 'The explanation service did not answer. Try again.');
  if (res.status === 402) throw new HttpError(503, 'The explanation service is out of credit. Tell your faculty.');
  if (!res.ok) throw new HttpError(502, `The explanation service failed (${res.status}).`);
  const body = await res.json();
  const text = body?.choices?.[0]?.message?.content;
  if (typeof text !== 'string' || !text.trim()) throw new HttpError(502, 'The explanation came back empty.');
  return { text: text.trim(), model: body.model ?? 'deepseek-chat' };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json(405, { error: { message: 'POST only.' } });
  try {
    return json(200, { result: await handle(req) });
  } catch (e) {
    const status = e instanceof HttpError ? e.status : 500;
    const message = e instanceof HttpError ? e.message : 'Unexpected server error.';
    if (!(e instanceof HttpError)) console.error(e);
    return json(status, { error: { message } });
  }
});
