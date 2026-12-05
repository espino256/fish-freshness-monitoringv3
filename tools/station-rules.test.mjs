// Emulator tests for lab station sessions and record attribution
// (database.rules.json: /stations, /station_sessions, /attributions).
import { readFile } from 'node:fs/promises';
import { before, after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { ref, set, get, update, serverTimestamp } from 'firebase/database';

let env;
const endpoint = process.env.FIREBASE_DATABASE_EMULATOR_HOST
  ? new URL(`http://${process.env.FIREBASE_DATABASE_EMULATOR_HOST}`)
  : null;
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

const person = (uid, appRole = 'inspector') =>
  env.authenticatedContext(uid, { email_verified: true, role: 'authenticated', app_role: appRole }).database();
const student = (uid) => person(uid, 'inspector');
const faculty = (uid = 'prof') => person(uid, 'admin');
const consumer = (uid = 'viewer') => person(uid, 'consumer');
const phDevice = (uid = 'sensor1') => env.authenticatedContext(uid, { role: 'ph_device', app_role: 'ph_device' }).database();
const seed = (path, value) => env.withSecurityRulesDisabled((ctx) => set(ref(ctx.database(), path), value));

const STATION = 'lab-1';
const holderOf = (uid, name = uid) => ({ holderKind: 'account', holderUid: uid, holderName: name });
const walkIn = (name = 'Juan', section = 'BSFi 2A') => ({ holderKind: 'walkin', holderName: name, section });

function startUpdate(sessionId, startedBy, holder, previous) {
  const fields = { ...holder, startedBy, startedAt: serverTimestamp() };
  return {
    [`stations/${STATION}/current`]: { sessionId, ...fields, lastActiveAt: serverTimestamp() },
    [`station_sessions/${sessionId}`]: { stationId: STATION, ...fields },
    ...(previous ? {
      [`station_sessions/${previous.id}/endedAt`]: serverTimestamp(),
      [`station_sessions/${previous.id}/endedBy`]: startedBy,
      [`station_sessions/${previous.id}/endReason`]: previous.reason,
    } : {}),
  };
}
const start = (db, sessionId, startedBy, holder, previous) =>
  update(ref(db), startUpdate(sessionId, startedBy, holder, previous));

async function seedSession(sessionId, holder, startedBy, lastActiveAt = Date.now()) {
  await seed(`stations/${STATION}/current`, { sessionId, ...holder, startedBy, startedAt: lastActiveAt, lastActiveAt });
  await seed(`station_sessions/${sessionId}`, { stationId: STATION, ...holder, startedBy, startedAt: lastActiveAt });
}
const seedCapture = (id, createdBy) => seed(`visual_inspections/${id}`, { createdBy, part: 'gills' });
const stamp = (extra) => ({ stationId: STATION, attributedAt: serverTimestamp(), ...extra });

test('a student starts a session for themself, not for someone else', async () => {
  await assertSucceeds(start(student('ana'), 's1', 'ana', holderOf('ana', 'Ana')));
  await env.clearDatabase();
  await assertFails(start(student('ana'), 's1', 'ana', holderOf('ben')));
  await assertFails(start(student('ana'), 's1', 'ben', holderOf('ben')));
});

test('walk-ins need a section and no account; consumers and devices cannot start', async () => {
  await assertSucceeds(start(student('ana'), 's1', 'ana', walkIn()));
  await env.clearDatabase();
  await assertFails(start(student('ana'), 's1', 'ana', { holderKind: 'walkin', holderName: 'Juan' }));
  await assertFails(start(student('ana'), 's1', 'ana', { ...walkIn(), holderUid: 'juan' }));
  await assertFails(start(consumer('ana'), 's1', 'ana', holderOf('ana')));
  await assertFails(start(phDevice('ana'), 's1', 'ana', holderOf('ana')));
});

test('anyone may take over, and the previous session is closed in the log', async () => {
  await seedSession('s1', holderOf('ana'), 'ana');
  await assertSucceeds(start(student('ben'), 's2', 'ben', holderOf('ben'), { id: 's1', reason: 'taken_over' }));
  const log = (await get(ref(faculty(), 'station_sessions/s1'))).val();
  if (log.endReason !== 'taken_over' || log.endedBy !== 'ben') throw new Error('log not closed');
  // A closed log entry is final.
  await assertFails(set(ref(student('ben'), 'station_sessions/s1/endReason'), 'ended'));
});

test('only the holder, faculty, or anyone after timeout can end a session', async () => {
  await seedSession('s1', holderOf('ana'), 'ana');
  await assertFails(set(ref(student('ben'), `stations/${STATION}/current`), null));
  await assertSucceeds(set(ref(faculty(), `stations/${STATION}/current`), null));
  await seedSession('s2', holderOf('ana'), 'ana');
  await assertSucceeds(set(ref(student('ana'), `stations/${STATION}/current`), null));
  await seedSession('s3', holderOf('ana'), 'ana', Date.now() - 21 * 60 * 1000);
  await assertSucceeds(set(ref(student('ben'), `stations/${STATION}/current`), null));
});

test('the operator who started a walk-in session can end it', async () => {
  await seedSession('s1', walkIn(), 'ana');
  await assertSucceeds(set(ref(student('ana'), `stations/${STATION}/current`), null));
});

test('heartbeat: only the person in charge, only lastActiveAt, only to now', async () => {
  await seedSession('s1', holderOf('ana'), 'ana', Date.now() - 60_000);
  const path = `stations/${STATION}/current/lastActiveAt`;
  await assertSucceeds(set(ref(student('ana'), path), serverTimestamp()));
  await assertFails(set(ref(student('ben'), path), serverTimestamp()));
  await assertFails(set(ref(student('ana'), path), Date.now() + 3_600_000));
  await assertFails(set(ref(student('ana'), `stations/${STATION}/current/holderName`), 'Someone else'));
});

test('station status is readable by inspectors and faculty only', async () => {
  await seedSession('s1', holderOf('ana'), 'ana');
  await assertSucceeds(get(ref(student('ben'), 'stations')));
  await assertSucceeds(get(ref(faculty(), 'station_sessions')));
  await assertFails(get(ref(consumer(), 'stations')));
  await assertFails(get(ref(phDevice(), 'stations')));
});

test('a capture is credited to the live holder only with matching details', async () => {
  await seedSession('s1', holderOf('ana', 'Ana'), 'ana');
  await seedCapture('c1', 'ana');
  await seedCapture('c2', 'ana');
  await seedCapture('c3', 'ben');
  const ana = student('ana');
  await assertSucceeds(set(ref(ana, 'attributions/captures/c1'),
    stamp({ status: 'attributed', sessionId: 's1', ...holderOf('ana', 'Ana'), attributedBy: 'ana' })));
  // Wrong holder name, wrong session, or crediting someone else's capture fails.
  await assertFails(set(ref(ana, 'attributions/captures/c2'),
    stamp({ status: 'attributed', sessionId: 's1', ...holderOf('ana', 'Someone'), attributedBy: 'ana' })));
  await assertFails(set(ref(ana, 'attributions/captures/c2'),
    stamp({ status: 'attributed', sessionId: 'other', ...holderOf('ana', 'Ana'), attributedBy: 'ana' })));
  await assertFails(set(ref(ana, 'attributions/captures/c3'),
    stamp({ status: 'attributed', sessionId: 's1', ...holderOf('ana', 'Ana'), attributedBy: 'ana' })));
  // Stamps are write-once for students.
  await assertFails(set(ref(ana, 'attributions/captures/c1'), stamp({ status: 'unclaimed', attributedBy: 'ana' })));
});

test('a capture saved by another student during a session goes to the holder', async () => {
  await seedSession('s1', walkIn('Juan', 'BSFi 2A'), 'ana');
  await seedCapture('c1', 'ben');
  await assertSucceeds(set(ref(student('ben'), 'attributions/captures/c1'),
    stamp({ status: 'attributed', sessionId: 's1', ...walkIn('Juan', 'BSFi 2A'), attributedBy: 'ben' })));
});

test('an expired session cannot be credited; the capture is unclaimed instead', async () => {
  await seedSession('s1', holderOf('ana'), 'ana', Date.now() - 21 * 60 * 1000);
  await seedCapture('c1', 'ana');
  const ana = student('ana');
  await assertFails(set(ref(ana, 'attributions/captures/c1'),
    stamp({ status: 'attributed', sessionId: 's1', ...holderOf('ana'), attributedBy: 'ana' })));
  await assertSucceeds(set(ref(ana, 'attributions/captures/c1'), stamp({ status: 'unclaimed', attributedBy: 'ana' })));
});

test('pH measurements are stamped by their recorder; raw readings are server-only', async () => {
  await seedSession('s1', holderOf('ana'), 'ana');
  await seed('measurement_history/m1', { createdBy: 'ana', ph: 6.5 });
  await seed('readings/r1', { deviceId: 'sensor1', ph: 6.5 });
  await assertSucceeds(set(ref(student('ana'), 'attributions/measurements/m1'),
    stamp({ status: 'attributed', sessionId: 's1', ...holderOf('ana'), attributedBy: 'ana' })));
  await assertFails(set(ref(student('ana'), 'attributions/readings/r1'), stamp({ status: 'unclaimed', attributedBy: 'ana' })));
  await assertFails(set(ref(phDevice(), 'attributions/readings/r1'), stamp({ status: 'unclaimed', attributedBy: 'sensor1' })));
});

test('faculty assign unclaimed or unstamped captures; students cannot', async () => {
  await seedCapture('c1', 'ana');
  await seedCapture('c2', 'ana');
  await seed('attributions/captures/c1', { stationId: STATION, status: 'unclaimed', attributedBy: 'ana', attributedAt: 1000 });
  const assigned = (extra) => ({
    stationId: STATION, status: 'assigned', ...walkIn('Juan', 'BSFi 2A'),
    assignedBy: 'prof', assignedAt: serverTimestamp(), ...extra,
  });
  await assertSucceeds(set(ref(faculty(), 'attributions/captures/c1'), assigned({ attributedBy: 'ana', attributedAt: 1000 })));
  // Faculty cannot rewrite who originally stamped it.
  await assertFails(set(ref(faculty(), 'attributions/captures/c1'), assigned({ attributedBy: 'prof', attributedAt: 1000 })));
  await assertSucceeds(set(ref(faculty(), 'attributions/captures/c2'), assigned({ attributedBy: 'prof', attributedAt: serverTimestamp() })));
  await assertFails(set(ref(student('ana'), 'attributions/captures/c2'),
    assigned({ assignedBy: 'ana', attributedBy: 'ana', attributedAt: serverTimestamp() })));
  // Records that do not exist cannot be assigned.
  await assertFails(set(ref(faculty(), 'attributions/captures/missing'), assigned({ attributedBy: 'prof', attributedAt: serverTimestamp() })));
});

test('attribution schema rejects unknown kinds and extra fields', async () => {
  await seedSession('s1', holderOf('ana'), 'ana');
  await seedCapture('c1', 'ana');
  await assertFails(set(ref(student('ana'), 'attributions/photos/c1'), stamp({ status: 'unclaimed', attributedBy: 'ana' })));
  await assertFails(set(ref(student('ana'), 'attributions/captures/c1'), stamp({ status: 'unclaimed', attributedBy: 'ana', grade: 'A' })));
});
