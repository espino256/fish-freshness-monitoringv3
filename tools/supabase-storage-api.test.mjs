// Explicit staging/local Storage HTTP tests. NEVER targets the production project.
// The real Firebase tokens are provided externally and are never logged.
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
const url = process.env.SUPABASE_TEST_URL;
const key = process.env.SUPABASE_TEST_PUBLISHABLE_KEY;
const tokens = ['CONSUMER','VENDOR','INSPECTOR','ADMIN','SUPER_ADMIN','UNVERIFIED','PH_DEVICE','CAMERA_DEVICE','EXPIRED','DISABLED'];
if (!url || !key || tokens.some(role => !process.env[`SUPABASE_TEST_${role}_TOKEN`])) {
  console.error('BLOCKED: staging URL, public key and real Firebase test-account tokens are required. No requests were sent.');
  process.exit(2);
}
if (new URL(url).hostname === 'lctbjufgqmuvkzshhsdl.supabase.co') {
  console.error('Refusing production writes. Use isolated staging/local infrastructure.');
  process.exit(2);
}
const bytes = await readFile(new URL('../docs/ai_integration/fixtures/gills_preprocessing_v3_tf221/rgb.jpg', import.meta.url));
const uid = token => JSON.parse(Buffer.from(token.split('.')[1], 'base64url')).sub;
const tokenFor = role => process.env[`SUPABASE_TEST_${role}_TOKEN`];
const base = `${url.replace(/\/$/,'')}/storage/v1`;
async function request(path, {token, method = 'GET', body, type = 'image/jpeg'} = {}) {
  return fetch(`${base}/${path}`, {method, body, headers: {
    apikey: key, ...(token ? {Authorization: `Bearer ${token}`} : {}),
    'Content-Type': type, 'x-upsert': 'false',
  }, signal: AbortSignal.timeout(30000)});
}
const id = `authorization-${Date.now()}`;
for (const role of tokens.slice(0,5)) {
  const token = tokenFor(role), path = `${uid(token)}/gills/${id}-${role}.jpg`;
  const response = await request(`object/fish-inspections/${path}`, {token, method:'POST', body:bytes});
  assert.ok(response.ok, `${role}: owned upload denied (HTTP ${response.status})`);
  const read = await request(`object/authenticated/fish-inspections/${path}`, {token});
  assert.ok(read.ok, `${role}: authenticated read denied`);
  assert.deepEqual(Buffer.from(await read.arrayBuffer()), bytes, `${role}: read-back differs`);
  assert.ok(!(await request(`object/fish-inspections/${path}`, {token,method:'POST',body:bytes})).ok, 'duplicate upload must not overwrite');
  if (role === 'CONSUMER') {
    assert.ok(!(await request(`object/authenticated/fish-inspections/${path}`, {token:tokenFor('VENDOR')})).ok, 'cross-user read');
    assert.ok(!(await request(`object/authenticated/fish-inspections/${path}`)).ok, 'anonymous read');
    for (const denied of tokens.slice(5)) {
      assert.ok(!(await request(`object/fish-inspections/${uid(tokenFor(denied))}/gills/${id}-${denied}.jpg`,
        {token:tokenFor(denied),method:'POST',body:bytes})).ok, `${denied}: unauthorized upload`);
    }
    assert.ok(!(await request(`object/fish-inspections/${uid(token)}/invalid/${id}.jpg`, {token,method:'POST',body:bytes})).ok, 'invalid path');
    assert.ok(!(await request(`object/fish-inspections/${uid(token)}/eyes/${id}.jpg`, {token,method:'POST',body:bytes,type:'application/pdf'})).ok, 'invalid MIME');
    assert.ok(!(await request(`object/fish-inspections/${uid(token)}/scales/${id}.jpg`, {token,method:'POST',body:Buffer.alloc(10485761)})).ok, 'oversized upload');
  }
  console.log(`PASS ${role}: private upload/read-back and duplicate prevention`);
}
console.log('PASS staging authorization checks. Keep fixture objects for owner-reviewed cleanup.');
