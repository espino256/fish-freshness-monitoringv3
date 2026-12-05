// node --test explain-result.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  canExplain,
  makeRateLimiter,
  parseRequest,
  userPrompt,
} from '../supabase/functions/explain-result/prompt.js';

test('only verified students and faculty may ask', () => {
  assert.equal(canExplain({ email_verified: true, app_role: 'inspector' }), true);
  assert.equal(canExplain({ email_verified: true, app_role: 'admin' }), true);
  assert.equal(canExplain({ email_verified: false, app_role: 'inspector' }), false);
  assert.equal(canExplain({ email_verified: true, app_role: 'consumer' }), false);
  assert.equal(canExplain(undefined), false);
});

test('parses a normal request and rejects bad input', () => {
  const ok = parseRequest({ part: 'Eyes', prediction: 'Fresh', score: 0.889, threshold: 0.85, modelVersion: '8.0.0' });
  assert.deepEqual(ok.value, { part: 'Eyes', prediction: 'Fresh', score: 0.889, threshold: 0.85, ph: null, modelVersion: '8.0.0' });
  assert.ok(parseRequest({ part: 'Tail', prediction: 'Fresh' }).error);
  assert.ok(parseRequest({ part: 'Eyes', prediction: 'Rotten' }).error);
  assert.ok(parseRequest({ part: 'Eyes', prediction: 'Fresh', score: 3 }).error);
  assert.ok(parseRequest({ part: 'Eyes', prediction: 'Fresh', ph: 20 }).error);
  assert.equal(parseRequest({ part: 'Gills', prediction: 'Inconclusive' }).value.score, null);
  assert.equal(parseRequest({ part: 'Eyes', prediction: 'Fresh', modelVersion: 'x'.repeat(200) }).value.modelVersion.length, 80);
});

test('prompt carries only the given facts', () => {
  const p = userPrompt({ part: 'Eyes', prediction: 'Fresh', score: 0.889, threshold: 0.85, ph: 6.4, modelVersion: '8.0.0' });
  assert.match(p, /Eyes/);
  assert.match(p, /88\.9%/);
  assert.match(p, /85%/);
  assert.match(p, /pH for this fish: 6\.4/);
  assert.doesNotMatch(userPrompt({ part: 'Eyes', prediction: 'Fresh', score: null, threshold: 0.85, ph: null, modelVersion: 'v' }), /pH/);
});

test('rate limiter caps each account separately', () => {
  const allow = makeRateLimiter({ limit: 2, windowMs: 1000 });
  assert.equal(allow('a', 0), true);
  assert.equal(allow('a', 10), true);
  assert.equal(allow('a', 20), false);
  assert.equal(allow('b', 20), true);
  assert.equal(allow('a', 1500), true);
});
