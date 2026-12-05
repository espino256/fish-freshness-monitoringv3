// Pure request checks and prompt text for the explain-result Edge Function.
// Plain ES module so both Deno (the function) and Node (tools/ tests) load it.

export const PARTS = ['Gills', 'Eyes', 'Skin / Scales'];
export const PREDICTIONS = ['Fresh', 'Moderate', 'Spoiled', 'Inconclusive'];
export const EXPLAIN_ROLES = ['inspector', 'admin'];

/// Only verified students (inspector) and faculty (admin) may ask.
export function canExplain(claims) {
  const c = claims || {};
  return c.email_verified === true && EXPLAIN_ROLES.includes(c.app_role);
}

/// Returns {value} with a clean request, or {error} with a message.
export function parseRequest(body) {
  const b = body && typeof body === 'object' ? body : {};
  if (!PARTS.includes(b.part)) return { error: 'Unknown fish part.' };
  if (!PREDICTIONS.includes(b.prediction)) return { error: 'Unknown prediction.' };
  const score = b.score === undefined || b.score === null ? null : Number(b.score);
  if (score !== null && !(score >= 0 && score <= 1)) return { error: 'Score must be between 0 and 1.' };
  const threshold = Number(b.threshold ?? 0.85);
  if (!(threshold > 0 && threshold <= 1)) return { error: 'Bad threshold.' };
  const ph = b.ph === undefined || b.ph === null ? null : Number(b.ph);
  if (ph !== null && !(ph >= 0 && ph <= 14)) return { error: 'pH must be between 0 and 14.' };
  const modelVersion = typeof b.modelVersion === 'string' ? b.modelVersion.slice(0, 80) : 'unknown';
  return { value: { part: b.part, prediction: b.prediction, score, threshold, ph, modelVersion } };
}

export const SYSTEM_PROMPT = [
  'You help fisheries students understand an experimental fish-freshness photo classifier in a university lab app.',
  'Write for a student in plain English, 90 to 140 words, as plain text: no markdown, no bold, no headings; you may use up to 4 short lines starting with "- ".',
  'Explain what the predicted class usually looks like for this fish part, what the score means, and 2 or 3 things the student should physically check to confirm.',
  'The model is experimental and not independently validated; say so briefly. Never say the fish is safe or unsafe to eat.',
  'Only when the prediction is Inconclusive or the score is below the threshold, explain why that happens (lighting, blur, wrong part in frame) and how to retake the photo; otherwise do not mention retaking.',
  'Do not invent numbers that were not given.',
].join(' ');

export function userPrompt(r) {
  const lines = [
    `Fish part photographed: ${r.part}`,
    `Model prediction: ${r.prediction}`,
    `Model score (uncalibrated softmax): ${r.score === null ? 'not available' : `${(r.score * 100).toFixed(1)}%`}`,
    `App acceptance threshold: ${(r.threshold * 100).toFixed(0)}%`,
    `Model: ${r.modelVersion}`,
  ];
  if (r.ph !== null) lines.push(`Recorded pH for this fish: ${r.ph}`);
  return lines.join('\n');
}

/// Small per-account limit kept in function memory (resets on cold start).
export function makeRateLimiter({ limit = 30, windowMs = 60 * 60 * 1000 } = {}) {
  const hits = new Map();
  return (uid, now = Date.now()) => {
    const recent = (hits.get(uid) || []).filter((t) => now - t < windowMs);
    if (recent.length >= limit) {
      hits.set(uid, recent);
      return false;
    }
    recent.push(now);
    hits.set(uid, recent);
    return true;
  };
}
