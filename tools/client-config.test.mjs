import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validClientConfig } from './client-config.mjs';
const url = 'https://lctbjufgqmuvkzshhsdl.supabase.co';
const jwt = payload => `eyJ.${Buffer.from(JSON.stringify(payload)).toString('base64url')}.fixture`;
test('client config accepts publishable or matching anon keys only', () => {
  assert.equal(validClientConfig(url, 'sb_publishable_fixture'), true);
  assert.equal(validClientConfig(url, jwt({ role: 'anon', ref: 'lctbjufgqmuvkzshhsdl' })), true);
  for (const key of ['', 'random', 'sb_secret_fixture', jwt({ role: 'service_role' }), 'bad.bad.bad',
    jwt({ role: 'anon', ref: 'lctbjufgqmuvkzshhsdl' }) + '&invalid']) {
    assert.equal(validClientConfig(url, key), false);
  }
  for (const value of ['', 'http://lctbjufgqmuvkzshhsdl.supabase.co', `${url}/path`, 'https://other.supabase.co']) {
    assert.equal(validClientConfig(value, 'sb_publishable_fixture'), false);
  }
});
