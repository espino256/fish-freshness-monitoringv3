// Emulator tests for /support_tickets and /admin_audit (database.rules.json).
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { before, after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { ref, set, get, update, query, orderByChild, equalTo, serverTimestamp } from 'firebase/database';

let env;
const endpoint = process.env.FIREBASE_DATABASE_EMULATOR_HOST
  ? new URL(`http://${process.env.FIREBASE_DATABASE_EMULATOR_HOST}`) : null;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-aquasense',
    database: {
      host: endpoint?.hostname.replace(/^\[|\]$/g, '') ?? '127.0.0.1',
      port: Number(process.env.RULES_TEST_DATABASE_PORT ?? endpoint?.port ?? 39741),
      rules: await readFile(new URL('../database.rules.json', import.meta.url), 'utf8'),
    },
  });
});
beforeEach(async () => env.clearDatabase());
after(async () => env?.cleanup());

const ctx = (uid, claims) => env.authenticatedContext(uid, { email: `${uid}@example.com`, ...claims }).database();
const student = (uid) => ctx(uid, { email_verified: true, role: 'authenticated', app_role: 'inspector' });
const noRole = (uid) => ctx(uid, { email_verified: false });
const faculty = (uid = 'prof') => ctx(uid, { email_verified: true, role: 'authenticated', app_role: 'admin' });
const superAdmin = (uid = 'boss') => ctx(uid, { email_verified: true, role: 'authenticated', app_role: 'admin', super_admin: true });
const device = (uid = 'sensor1') => ctx(uid, { role: 'ph_device', app_role: 'ph_device' });
const seed = (path, value) => env.withSecurityRulesDisabled((c) => set(ref(c.database(), path), value));

const ticket = (uid, extra = {}) => ({
  createdBy: uid, createdByEmail: `${uid}@example.com`, createdByName: uid,
  category: 'account', subject: 'Cannot save captures', message: 'Permission denied when saving.',
  status: 'open', createdAt: serverTimestamp(), updatedAt: serverTimestamp(), ...extra,
});
const seeded = (uid, extra = {}) => ({ ...ticket(uid), createdAt: 1000, updatedAt: 1000, ...extra });

test('anyone signed in can file a request, even with no role or unverified email', async () => {
  await assertSucceeds(set(ref(student('ana'), 'support_tickets/t1'), ticket('ana')));
  await assertSucceeds(set(ref(noRole('new'), 'support_tickets/t2'), ticket('new')));
  await assertFails(set(ref(env.unauthenticatedContext().database(), 'support_tickets/t3'), ticket('x')));
  await assertFails(set(ref(device(), 'support_tickets/t4'), ticket('sensor1')));
});

test('requests cannot be filed as someone else, pre-answered, or with a fake email', async () => {
  const db = student('ana');
  await assertFails(set(ref(db, 'support_tickets/t1'), ticket('ben')));
  await assertFails(set(ref(db, 'support_tickets/t1'), ticket('ana', { status: 'resolved' })));
  await assertFails(set(ref(db, 'support_tickets/t1'), ticket('ana', { response: 'fixed', handledBy: 'ana' })));
  await assertFails(set(ref(db, 'support_tickets/t1'), ticket('ana', { createdByEmail: 'dean@example.com' })));
  await assertFails(set(ref(db, 'support_tickets/t1'), ticket('ana', { category: 'grades' })));
  await assertFails(set(ref(db, 'support_tickets/t1'), ticket('ana', { extra: 1 })));
});

test('users read only their own requests; faculty and super admin read all', async () => {
  await seed('support_tickets/t1', seeded('ana'));
  await seed('support_tickets/t2', seeded('ben'));
  const mine = (db, uid) => get(query(ref(db, 'support_tickets'), orderByChild('createdBy'), equalTo(uid)));
  await assertSucceeds(mine(student('ana'), 'ana'));
  await assertFails(mine(student('ana'), 'ben'));
  await assertFails(get(ref(student('ana'), 'support_tickets')));
  await assertSucceeds(get(ref(student('ana'), 'support_tickets/t1')));
  await assertFails(get(ref(student('ana'), 'support_tickets/t2')));
  await assertSucceeds(get(ref(faculty(), 'support_tickets')));
  await assertSucceeds(get(ref(superAdmin(), 'support_tickets')));
});

test('faculty and super admin handle requests without altering what was reported', async () => {
  await seed('support_tickets/t1', seeded('ana'));
  const handle = (extra) => ({ status: 'accepted', handledBy: 'prof', handledByName: 'Prof', response: 'Looking into it',
    updatedAt: serverTimestamp(), ...extra });
  await assertSucceeds(update(ref(faculty(), 'support_tickets/t1'), handle()));
  await assertSucceeds(update(ref(superAdmin(), 'support_tickets/t1'),
    handle({ status: 'resolved', handledBy: 'boss' })));
  await assertFails(update(ref(faculty(), 'support_tickets/t1'), handle({ message: 'edited' })));
  await assertFails(update(ref(faculty(), 'support_tickets/t1'), handle({ handledBy: 'someone' })));
  await assertFails(update(ref(faculty(), 'support_tickets/t1'), handle({ status: 'open' })));
});

test('students cannot handle requests, including their own', async () => {
  await seed('support_tickets/t1', seeded('ana'));
  await assertFails(update(ref(student('ana'), 'support_tickets/t1'),
    { status: 'resolved', handledBy: 'ana', updatedAt: serverTimestamp() }));
  await assertFails(set(ref(student('ana'), 'support_tickets/t1'), null));
});

test('admin audit log is readable by the super admin only and written by the server only', async () => {
  await seed('admin_audit/a1', { action: 'set_role', by: 'boss', target: 'ana', at: 1 });
  await assertSucceeds(get(ref(superAdmin(), 'admin_audit')));
  await assertFails(get(ref(faculty(), 'admin_audit')));
  await assertFails(set(ref(superAdmin(), 'admin_audit/a2'), { action: 'fake' }));
});
