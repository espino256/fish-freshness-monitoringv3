// Unit tests for supabase/functions/admin-roles/roles.js (the role rules the
// Supabase Edge Function enforces).
import assert from 'node:assert/strict';
import { test } from 'node:test';
import * as roles from '../supabase/functions/admin-roles/roles.js';

const acct = (localId, claims, extra = {}) => ({
  localId, emailVerified: true, customAttributes: claims === undefined ? undefined : JSON.stringify(claims), ...extra,
});

test('super admin needs current admin + flag + verified email + enabled account', () => {
  assert.equal(roles.isSuperAdmin(acct('b', { app_role: 'admin', super_admin: true })), true);
  assert.equal(roles.isSuperAdmin(acct('b', { app_role: 'admin' })), false);
  assert.equal(roles.isSuperAdmin(acct('b', { app_role: 'admin', super_admin: true }, { emailVerified: false })), false);
  assert.equal(roles.isSuperAdmin(acct('b', { app_role: 'admin', super_admin: true }, { disabled: true })), false);
  assert.equal(roles.isSuperAdmin(null), false);
});

test('first open: no role becomes consumer; existing, legacy and device roles are kept', () => {
  assert.deepEqual(roles.defaultClaims({}), { role: 'authenticated', app_role: 'consumer' });
  assert.equal(roles.defaultClaims({ role: 'authenticated', app_role: 'inspector' }), null);
  assert.deepEqual(roles.defaultClaims({ app_role: 'inspector' }), { role: 'authenticated', app_role: 'inspector' });
  assert.deepEqual(roles.defaultClaims({ role: 'admin' }), { role: 'authenticated', app_role: 'admin' });
  assert.equal(roles.defaultClaims({ role: 'ph_device', app_role: 'ph_device' }), null);
  assert.deepEqual(roles.defaultClaims({ role: 'authenticated' }), { role: 'authenticated', app_role: 'consumer' });
});

test('role changes are refused for self, devices, unknown roles and unverified staff', () => {
  assert.equal(roles.checkRoleChange({ callerUid: 'boss', target: acct('ana', {}), role: 'inspector' }), null);
  assert.match(roles.checkRoleChange({ callerUid: 'boss', target: acct('boss', {}), role: 'consumer' }), /own role/);
  assert.match(roles.checkRoleChange({ callerUid: 'boss', target: acct('s1', { app_role: 'ph_device' }), role: 'admin' }), /Device/);
  assert.match(roles.checkRoleChange({ callerUid: 'boss', target: acct('ana', {}), role: 'ph_device' }), /Unknown/);
  assert.match(roles.checkRoleChange({ callerUid: 'boss', target: acct('ana', {}, { emailVerified: false }), role: 'admin' }), /Verify/);
  assert.equal(roles.checkRoleChange({ callerUid: 'boss', target: acct('ana', {}, { emailVerified: false }), role: 'consumer' }), null);
  assert.match(roles.checkRoleChange({ callerUid: 'boss', target: null, role: 'admin' }), /not found/);
});

test('claimsFor sets the super flag only for super_admin', () => {
  assert.deepEqual(roles.claimsFor({ foo: 1 }, 'super_admin'), { foo: 1, role: 'authenticated', app_role: 'admin', super_admin: true });
  assert.deepEqual(roles.claimsFor({ app_role: 'admin', super_admin: true }, 'admin'), { role: 'authenticated', app_role: 'admin' });
});

test('publicUser maps Identity Toolkit accounts', () => {
  const u = roles.publicUser(acct('ana', { app_role: 'admin', super_admin: true }, { email: 'a@x.ph', lastLoginAt: '1700000000000' }));
  assert.equal(u.role, 'super_admin');
  assert.equal(u.lastSignInAt, 1700000000000);
  assert.equal(roles.publicUser(acct('x', undefined)).role, 'none');
});


test('provisioning rejects disabled/missing accounts and preserves mixed device claims and super administrators', () => {
  assert.equal(roles.canProvision(acct('new', {})), true);
  assert.equal(roles.canProvision(acct('disabled', {}, {disabled: true})), false);
  assert.equal(roles.canProvision(null), false);
  assert.equal(roles.isSuperAdmin(acct('device', {role:'ph_device',app_role:'admin',super_admin:true})), false);
  assert.match(roles.checkRoleChange({callerUid:'boss', target:acct('device', {role:'ph_device',app_role:'consumer'}),role:'admin'}), /Device/);
  assert.equal(roles.defaultClaims({role:'ph_device',app_role:'consumer'}), null);
  assert.equal(roles.defaultClaims({role:'admin',app_role:'camera_device'}), null);
  assert.deepEqual(roles.defaultClaims({role:'admin',super_admin:true}),
    {role:'authenticated',app_role:'admin',super_admin:true});
  assert.deepEqual(roles.defaultClaims({role:'super_admin'}),
    {role:'authenticated',app_role:'admin',super_admin:true});
});
