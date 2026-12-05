import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { before, after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { ref, set, get, query, orderByChild, equalTo, onValue, update, runTransaction, serverTimestamp } from 'firebase/database';
import { ref as objectRef, uploadBytes, getBytes, deleteObject } from 'firebase/storage';
let env;
function emulatorEndpoint(variable, explicitPortVariable, fallbackPort) {
  const endpoint = process.env[variable];
  const parsed = endpoint ? new URL(`http://${endpoint}`) : null;
  return {
    host: parsed?.hostname.replace(/^\[|\]$/g, '') ?? '127.0.0.1',
    port: Number(process.env[explicitPortVariable] ?? parsed?.port ?? fallbackPort),
  };
}
const database = emulatorEndpoint(
  'FIREBASE_DATABASE_EMULATOR_HOST',
  'RULES_TEST_DATABASE_PORT',
  39741,
);
const storage = emulatorEndpoint(
  'FIREBASE_STORAGE_EMULATOR_HOST',
  'RULES_TEST_STORAGE_PORT',
  39743,
);
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-aquasense',
    database: { ...database, rules: await readFile(new URL('../database.rules.json', import.meta.url), 'utf8') },
    storage: { ...storage, rules: await readFile(new URL('../storage.rules', import.meta.url), 'utf8') },
  });
});
beforeEach(async () => { await env.clearDatabase(); await env.clearStorage(); });
after(async () => { await env?.cleanup(); });
const human = (uid = 'user', role = 'inspector') => env.authenticatedContext(uid, { email_verified: true, role });
const migratedHuman = (uid = 'user', appRole = 'inspector') => env.authenticatedContext(uid, { email_verified: true, role: 'authenticated', app_role: appRole });
const device = (uid = 'sensor1') => env.authenticatedContext(uid, { role: 'ph_device' }).database();
const reading = (deviceId = 'sensor1') => ({ deviceId, ph: 6.5, adcRaw: 2048, measuredVoltage: 1.65, timestamp: serverTimestamp() });
const analysis = (createdBy = 'inspector1') => ({ sampleId: 'sample1', storagePath: 'samples/sample1/images/gills.jpg', meanHue: 10, classification: 'Fresh', timestamp: serverTimestamp(), createdBy, meanSaturation: 0.8, meanValue: 0.8, redFraction: 0.9, usableFraction: 1 });

const diagnostic = (deviceId = 'sensor1') => ({
  ...reading(deviceId), medium: 'WATER', stable: true,
  extrapolated: false, mode: 'SENSOR_TEST',
});

test('connection probe reads SDK clock metadata through a listener, not a server get', async () => {
  const db = human('probe-inspector').database();
  const offset = await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => reject(new Error('Clock metadata timed out')), 8000);
    onValue(ref(db, '.info/serverTimeOffset'), snapshot => {
      clearTimeout(timeout);
      resolve(snapshot.val());
    }, error => {
      clearTimeout(timeout);
      reject(error);
    }, { onlyOnce: true });
  });
  assert.equal(typeof offset, 'number');
  // The web SDK get() uses the server data tree, not its local .info tree.
  await assert.rejects(get(ref(db, '.info/serverTimeOffset')), /Invalid token in path/);
  await assertSucceeds(get(ref(db, 'telemetry')));
});

test('sensor tests allow own-device latest snapshot updates without creating fish data', async () => {
  const db = device();
  await assertSucceeds(set(ref(db, 'sensor_tests/sensor1'), diagnostic()));
  await assertSucceeds(set(ref(db, 'sensor_tests/sensor1'), {...diagnostic(), medium: 'BUFFER4', ph: 3.995, extrapolated: true}));
  const reader = human().database();
  for (const path of ['telemetry', 'readings']) {
    assert.equal((await get(ref(reader, path))).exists(), false, path);
  }
  await assertFails(set(ref(db, 'sensor_tests/sensor1'), null));
});

test('sensor tests deny anonymous, human, camera, conflicting and cross-device writes', async () => {
  const unauthorized = [
    env.unauthenticatedContext().database(), human('sensor1').database(),
    env.authenticatedContext('sensor1', {role: 'camera_device'}).database(),
    env.authenticatedContext('sensor1', {app_role: 'ph_device', role: 'inspector'}).database(),
    env.authenticatedContext('sensor1', {app_role: 'inspector', role: 'ph_device'}).database(),
    env.authenticatedContext('sensor1', {app_role: 'ph_device', role: 'camera_device'}).database(),
    env.authenticatedContext('sensor1', {app_role: 'consumer', role: 'ph_device'}).database(),
  ];
  for (const db of unauthorized) await assertFails(set(ref(db, 'sensor_tests/sensor1'), diagnostic()));
  await assertFails(set(ref(device(), 'sensor_tests/sensor2'), diagnostic('sensor2')));
  await assertFails(set(ref(device(), 'sensor_tests/sensor1'), diagnostic('sensor2')));
  const migrated = env.authenticatedContext('sensor1', {app_role: 'ph_device'}).database();
  await assertSucceeds(set(ref(migrated, 'sensor_tests/sensor1'), diagnostic()));
  const matching = env.authenticatedContext('sensor1', {app_role: 'ph_device', role: 'ph_device'}).database();
  await assertSucceeds(set(ref(matching, 'sensor_tests/sensor1'), diagnostic()));
});

test('sensor tests reject missing fields, invalid ranges, timestamps and schema extension', async () => {
  const db = device();
  for (const key of Object.keys(diagnostic())) {
    const row = diagnostic(); delete row[key];
    await assertFails(set(ref(db, 'sensor_tests/sensor1'), row));
  }
  for (const patch of [
    {ph: -1}, {ph: 14.1}, {ph: '7'}, {adcRaw: 0}, {adcRaw: 4095},
    {measuredVoltage: -1}, {measuredVoltage: 3300}, {timestamp: 1},
    {timestamp: Date.now() + 60000}, {medium: 'FISH'}, {stable: false},
    {stable: 'true'}, {mode: 'LIVE'}, {extrapolated: true}, {extra: true},
    {ledGreen: true}, {extrapolated: 0},
  ]) await assertFails(set(ref(db, 'sensor_tests/sensor1'), {...diagnostic(), ...patch}));
  await assertSucceeds(set(ref(db, 'sensor_tests/sensor1'), diagnostic()));
  await assertFails(update(ref(db, 'sensor_tests/sensor1'), {mode: null}));
  await assertFails(update(ref(db, 'sensor_tests/sensor1'), {ph: 8, timestamp: serverTimestamp()}));
});

test('sensor tests enforce extrapolation boundaries and all allowed media', async () => {
  const db = device();
  for (const medium of ['WATER', 'BUFFER4', 'BUFFER7']) {
    for (const ph of [0, 3.995, 4, 7, 7.04, 14]) {
      const extrapolated = ph < 4 || ph > 7;
      await assertSucceeds(set(ref(db, 'sensor_tests/sensor1'), {...diagnostic(), medium, ph, extrapolated}));
      await assertFails(set(ref(db, 'sensor_tests/sensor1'), {...diagnostic(), medium, ph, extrapolated: !extrapolated}));
    }
  }
});

test('sensor tests read access is verified inspectors/admins only, including migrated claims', async () => {
  await assertSucceeds(set(ref(device(), 'sensor_tests/sensor1'), diagnostic()));
  for (const role of ['inspector', 'admin']) {
    for (const reader of [human('reader', role), migratedHuman('reader', role)]) {
      await assertSucceeds(get(ref(reader.database(), 'sensor_tests')));
      await assertSucceeds(get(ref(reader.database(), 'sensor_tests/sensor1')));
    }
  }
  const forbidden = [env.unauthenticatedContext(),
    env.authenticatedContext('unverified', {email_verified: false, role: 'inspector'}),
    env.authenticatedContext('missing-verification', {role: 'admin'}),
    env.authenticatedContext('conflicting', {email_verified: true, app_role: 'inspector', role: 'ph_device'}),
    env.authenticatedContext('precedence', {email_verified: true, app_role: 'consumer', role: 'admin'}),
    ...['consumer', 'vendor', 'ph_device', 'camera_device', 'guest'].map(role => human('reader', role)),
  ];
  for (const reader of forbidden) {
    await assertFails(get(ref(reader.database(), 'sensor_tests')));
    await assertFails(get(ref(reader.database(), 'sensor_tests/sensor1')));
  }
});

test('diagnostic payloads cannot enter existing fish or analysis paths', async () => {
  const db = device();
  await assertFails(set(ref(db, 'telemetry/sensor1'), diagnostic()));
  await assertFails(set(ref(db, 'readings/diagnostic'), diagnostic()));
  await assertFails(set(ref(db, 'measurement_history/diagnostic'), diagnostic()));
  await assertFails(set(ref(human('sensor1').database(), 'measurement_history/diagnostic'), diagnostic()));
  await assertFails(set(ref(db, 'visual_inspections/diagnostic'), diagnostic()));
  await assertFails(set(ref(db, 'analyses/diagnostic'), diagnostic()));
});

test('anonymous, unverified and device users cannot read shared records', async () => {
  for (const db of [env.unauthenticatedContext().database(), env.authenticatedContext('unverified', {email_verified: false}).database(), device()]) {
    await assertFails(get(ref(db, 'readings')));
    await assertFails(get(ref(db, 'telemetry')));
    await assertFails(get(ref(db, 'analyses')));
    await assertFails(set(ref(db, 'FishSamples/current_reading'), reading()));
  }
  await assertSucceeds(get(ref(human().database(), 'readings')));
  await assertFails(get(ref(env.authenticatedContext('unknown-role', { email_verified: true, role: 'guest' }).database(), 'visual_inspections')));
  await assertSucceeds(get(query(ref(human('research-consumer', 'consumer').database(), 'visual_inspections'), orderByChild('createdBy'), equalTo('research-consumer'))));
});
test('registration saves an owner-bound profile without roles or privileges', async () => {
  const db = env.authenticatedContext('newUser', { email: 'new@example.com' }).database();
  await assertSucceeds(set(ref(db, 'users/newUser'), { displayName: 'New User', email: 'new@example.com', createdAt: serverTimestamp() }));
  await assertFails(update(ref(db, 'users/newUser'), { role: 'admin' }));
  await assertFails(set(ref(db, 'users/someoneElse'), { displayName: 'Other', email: 'new@example.com', createdAt: serverTimestamp() }));
  const other = env.authenticatedContext('otherNew', { email: 'other@example.com' }).database();
  await assertFails(set(ref(other, 'users/otherNew'), { displayName: 'Other', email: 'spoof@example.com', createdAt: serverTimestamp() }));
  await assertFails(set(ref(other, 'users/otherNew'), { displayName: 'Other', email: 'other@example.com', requestedRole: 'Inspector', createdAt: serverTimestamp() }));
  await assertFails(get(ref(human('other').database(), 'users/newUser')));
  await assertFails(set(ref(human('newUser', 'consumer').database(), 'analyses/new'), analysis('newUser')));
});
test('app_role takes precedence over legacy role and conflicting device claims deny human/device access', async () => {
  const legacyInspector = env.authenticatedContext('legacy-inspector', { email_verified: true, role: 'inspector' }).database();
  await assertSucceeds(set(ref(legacyInspector, 'analyses/legacy'), analysis('legacy-inspector')));
  const appConsumerLegacyAdmin = env.authenticatedContext('conflict-human', {
    email_verified: true, app_role: 'consumer', role: 'admin',
  }).database();
  await assertFails(set(ref(appConsumerLegacyAdmin, 'analyses/forbidden'), analysis('conflict-human')));
  await assertSucceeds(set(ref(appConsumerLegacyAdmin, 'measurement_history/forbidden'), {
    measurementId: 'forbidden', createdBy: 'conflict-human', fishOrSessionId: 'fish',
    ph: 6.5, status: 'ok', source: 'sensor', timestamp: serverTimestamp(),
  }));
  const humanLegacyDevice = env.authenticatedContext('conflict-device', {
    email_verified: true, app_role: 'inspector', role: 'ph_device',
  }).database();
  await assertFails(get(ref(humanLegacyDevice, 'visual_inspections')));
  await assertFails(set(ref(humanLegacyDevice, 'visual_inspections/forbidden'), {
    part: 'gills', classification: 'Unable to classify', imageUsable: true,
    width: 10, height: 10, experimentalModel: 'model', inferenceStatus: 'completed',
    timestamp: serverTimestamp(), createdBy: 'conflict-device', imageSource: 'camera',
  }));
  const deviceLegacyHuman = env.authenticatedContext('device-conflict', {
    email_verified: true, app_role: 'ph_device', role: 'inspector',
  }).database();
  await assertFails(set(ref(deviceLegacyHuman, 'readings/forbidden'), reading('device-conflict')));
});
test('device can atomically publish its live reading and append history', async () => {
  const db = device();
  await assertSucceeds(update(ref(db), { 'telemetry/sensor1': reading(), 'readings/record1': reading() }));
  await assertSucceeds(get(ref(human().database(), 'telemetry/sensor1')));
  await assertFails(set(ref(db, 'readings/record1'), reading()));
  await assertFails(set(ref(db, 'readings/record1'), null));
  await assertFails(set(ref(db, 'telemetry/anotherDevice'), reading()));
  await assertFails(set(ref(db, 'readings/spoof'), reading('anotherDevice')));
  await assertFails(set(ref(human('user', 'inspector').database(), 'readings/manual'), reading('user')));
});
test('malformed, stale or unexpected telemetry is denied', async () => {
  for (const [i, patch] of [{ph: 14.1}, {ph: -1}, {adcRaw: 4095}, {adcRaw: 0}, {measuredVoltage: 4}, {timestamp: 1}, {extra: true}].entries()) {
    await assertFails(set(ref(device(), `readings/bad${i}`), {...reading(), ...patch}));
  }
});
test('only approved inspectors can create immutable attributed analyses', async () => {
  const db = human('inspector1', 'inspector').database();
  await assertSucceeds(set(ref(db, 'analyses/a1'), analysis()));
  await assertFails(set(ref(db, 'analyses/a1'), analysis()));
  await assertFails(set(ref(db, 'analyses/a2'), analysis('other')));
  await assertFails(set(ref(db, 'analyses/a3'), {...analysis(), storagePath: 'samples/other/images/gills.jpg'}));
  await assertFails(set(ref(db, 'analyses/a4'), {...analysis(), meanSaturation: 2}));
  await assertFails(set(ref(human('vendor1', 'vendor').database(), 'analyses/a5'), analysis('vendor1')));
});
test('confirmed measurement history requires immutable authenticated ownership', async () => {
  const db = human('inspector1', 'inspector').database();
  const row = {
    measurementId: 'm1', createdBy: 'inspector1', fishOrSessionId: 'fish-1',
    ph: 6.8, status: 'UNVERIFIED', source: 'ESP32 DevKit V1', timestamp: serverTimestamp(),
  };
  await assertSucceeds(set(ref(db, 'measurement_history/m1'), row));
  await assertFails(set(ref(db, 'measurement_history/m1'), row));
  await assertFails(set(ref(human('other', 'inspector').database(), 'measurement_history/m2'), { ...row, measurementId: 'm2' }));
  await assertFails(set(ref(human('inspector2', 'inspector').database(), 'measurement_history/m3'), { ...row, measurementId: 'm3', createdBy: 'inspector1' }));
  await assertFails(set(ref(db, 'measurement_history/m4'), { ...row, measurementId: 'm4', createdBy: null }));
});
test('Supabase image references require an owner-bound verified inspector record', async () => {
  const db = migratedHuman('inspector1').database();
  const record = {
    part: 'gills', classification: 'Inconclusive', imageUsable: true,
    width: 640, height: 480, experimentalModel: 'gills.tflite',
    inferenceStatus: 'completed', timestamp: serverTimestamp(), createdBy: 'inspector1',
    revision: 1, isDeleted: false,
    imageSource: 'camera', imageStorage: {
      provider: 'supabase', bucket: 'fish-inspections',
      objectPath: 'inspector1/gills/inspection_1.jpg', contentType: 'image/jpeg',
      sizeBytes: 1234, sha256: 'a'.repeat(64),
    },
  };
  await assertSucceeds(set(ref(db, 'visual_inspections/inspection_1'), record));
  await assertFails(set(ref(migratedHuman('other').database(), 'visual_inspections/cross-user'), {
    ...record, createdBy: 'other',
    imageStorage: { ...record.imageStorage, objectPath: 'inspector1/gills/inspection_2.jpg' },
  }));
  await assertFails(set(ref(migratedHuman('inspector2').database(), 'visual_inspections/bad-size'), {
    ...record, createdBy: 'inspector2',
    imageStorage: { ...record.imageStorage, objectPath: 'inspector2/gills/inspection_3.jpg', sizeBytes: 10485761 },
  }));
  await assertFails(set(ref(migratedHuman('consumer', 'consumer').database(), 'visual_inspections/no-role'), {
    ...record, createdBy: 'consumer',
    imageStorage: { ...record.imageStorage, objectPath: 'consumer/gills/inspection_4.jpg' },
  }));
});
test('visual inspection revisions allow owner metadata edits and one audited soft deletion only', async () => {
  const db = human('inspector1', 'inspector').database();
  const path = 'visual_inspections/revision_1';
  const record = {
    part: 'gills', classification: 'Fresh', imageUsable: true, width: 640, height: 480,
    experimentalModel: 'gills.tflite', inferenceStatus: 'completed', timestamp: serverTimestamp(),
    createdBy: 'inspector1', sessionId: 'fish-1', confidence: 0.8, ph: 6.8,
    revision: 1, isDeleted: false, modelMappingVerified: true,
    thumb: 'small-thumbnail', imageSource: 'camera',
    imageStorage: { provider: 'supabase', bucket: 'fish-inspections', objectPath: 'inspector1/gills/revision_1.jpg', contentType: 'image/jpeg', sizeBytes: 1200, sha256: 'a'.repeat(64) },
  };
  await assertSucceeds(set(ref(db, path), record));
  const original = (await get(ref(db, path))).val();
  const result = await assertSucceeds(runTransaction(ref(db, path), (value) => ({
    ...value, notes: 'transaction update', revision: 2,
    updatedAt: serverTimestamp(), updatedBy: 'inspector1',
  })));
  assert.equal(result.committed, true);
  const transactionSnapshot = await get(ref(db, path));
  const transactionResult = transactionSnapshot.val();
  await assertSucceeds(update(ref(db, path), {
    sessionId: 'fish-2', revision: 3, updatedAt: serverTimestamp(), updatedBy: 'inspector1',
  }));
  const current = (await get(ref(db, path))).val();
  await assertSucceeds(set(ref(db, path), {
    ...current, notes: 'full record write', revision: 4,
    updatedAt: serverTimestamp(), updatedBy: 'inspector1',
  }));
  assert.equal(transactionResult.timestamp, original.timestamp);
  assert.equal((await get(ref(db, path))).val().timestamp, original.timestamp);
  await assertSucceeds(update(ref(db, path), {
    notes: 'visual observation', revision: 5,
    updatedAt: serverTimestamp(), updatedBy: 'inspector1',
  }));
  await assertFails(update(ref(human('other', 'inspector').database(), path), {
    notes: 'cross-user', revision: 3, updatedAt: serverTimestamp(), updatedBy: 'other',
  }));
  await assertFails(update(ref(db, path), {
    classification: 'Spoiled', revision: 6,
    updatedAt: serverTimestamp(), updatedBy: 'inspector1',
  }));
  await assertFails(update(ref(db, path), { thumb: null, revision: 6, updatedAt: serverTimestamp(), updatedBy: 'inspector1' }));
  await assertFails(update(ref(db, path), { 'imageStorage/sha256': 'b'.repeat(64), revision: 6, updatedAt: serverTimestamp(), updatedBy: 'inspector1' }));
  await assertFails(update(ref(db, path), { confidence: 0.1, revision: 6, updatedAt: serverTimestamp(), updatedBy: 'inspector1' }));
  await assertFails(update(ref(db, path), { timestamp: serverTimestamp(), revision: 6, updatedAt: serverTimestamp(), updatedBy: 'inspector1' }));
  const admin = human('admin1', 'admin').database();
  await assertSucceeds(update(ref(admin, path), { notes: 'admin review', revision: 6, updatedAt: serverTimestamp(), updatedBy: 'admin1' }));
  await assertFails(update(ref(human('attacker', 'inspector').database(), path), { notes: 'cross-user', revision: 7, updatedAt: serverTimestamp(), updatedBy: 'attacker' }));
  await assertSucceeds(update(ref(db, path), {
    isDeleted: true, deletedAt: serverTimestamp(), deletedBy: 'inspector1', deletionReason: 'duplicate',
    firestoreSync: { status: 'pending_admin_reconciliation' },
    revision: 7, updatedAt: serverTimestamp(), updatedBy: 'inspector1',
  }));
  const deleted = (await get(ref(db, path))).val();
  assert.equal(deleted.firestoreSync.status, 'pending_admin_reconciliation');
  await assertSucceeds(update(ref(db, `${path}/firestoreSync`), {
    status: 'synced', syncedAt: serverTimestamp(), syncedBy: 'inspector1',
  }));
  await assertFails(update(ref(human('attacker', 'inspector').database(), `${path}/firestoreSync`), {
    status: 'pending_admin_reconciliation',
  }));
  await assertFails(update(ref(db, `${path}/firestoreSync`), {
    status: 'pending_admin_reconciliation', syncedAt: serverTimestamp(), syncedBy: 'inspector1',
  }));
  await assertFails(update(ref(db, path), {
    isDeleted: false, revision: 8, updatedAt: serverTimestamp(), updatedBy: 'inspector1',
  }));
  await assertFails(update(ref(db, path), { notes: 'edit tombstone', revision: 8, updatedAt: serverTimestamp(), updatedBy: 'inspector1' }));
});

test('RTDB legacy record without revision can advance and invalid deletion metadata is denied', async () => {
  const owner = human('legacy-owner', 'inspector').database();
  const path = 'visual_inspections/legacy_revision';
  await assertSucceeds(set(ref(owner, path), {
    part: 'gills', classification: 'Inconclusive', imageUsable: true, width: 640, height: 480,
    experimentalModel: 'gills.tflite', inferenceStatus: 'completed', timestamp: serverTimestamp(),
    createdBy: 'legacy-owner', revision: 1, isDeleted: false,
  }));
  await env.withSecurityRulesDisabled(async (context) => {
    const legacyRef = ref(context.database(), path);
    const legacy = (await get(legacyRef)).val();
    delete legacy.revision;
    await set(legacyRef, legacy);
  });
  await assertSucceeds(update(ref(owner, path), {
    notes: 'legacy edit', revision: 2, updatedAt: serverTimestamp(), updatedBy: 'legacy-owner',
  }));
  await assertFails(update(ref(owner, path), {
    isDeleted: true, deletedAt: serverTimestamp(), deletedBy: 'attacker', revision: 3,
    updatedAt: serverTimestamp(), updatedBy: 'legacy-owner',
  }));
  await assertFails(update(ref(owner, path), {
    isDeleted: true, deletedAt: serverTimestamp(), deletedBy: 'legacy-owner', deletionReason: 'x'.repeat(301),
    revision: 3, updatedAt: serverTimestamp(), updatedBy: 'legacy-owner',
  }));
});
test('storage requires approved ownership, JPEG and verified readers', async () => {
  const storage = human('inspector1', 'inspector').storage();
  const path = 'samples/sample1/images/gills.jpg';
  const metadata = { contentType: 'image/jpeg', customMetadata: { ownerUid: 'inspector1' } };
  await assertSucceeds(uploadBytes(objectRef(storage, path), new Uint8Array([255,216,255,217]), metadata));
  await assertSucceeds(getBytes(objectRef(storage, path)));
  await assertFails(getBytes(objectRef(human('reader').storage(), path)));
  await assertSucceeds(getBytes(objectRef(human('admin-reader', 'admin').storage(), path)));
  await assertFails(getBytes(objectRef(env.unauthenticatedContext().storage(), path)));
  await assertFails(uploadBytes(objectRef(human('vendor1', 'vendor').storage(), 'samples/sample1/images/vendor.jpg'), new Uint8Array([1]), { ...metadata, customMetadata: {ownerUid: 'vendor1'} }));
  const conflictingRole = env.authenticatedContext('conflicting', { email_verified: true, app_role: 'consumer', role: 'admin' }).storage();
  await assertFails(uploadBytes(objectRef(conflictingRole, 'samples/sample1/images/conflicting.jpg'), new Uint8Array([1]), { ...metadata, customMetadata: {ownerUid: 'conflicting'} }));
  await assertFails(uploadBytes(objectRef(storage, 'samples/sample1/images/bad.jpg'), new Uint8Array([1]), { ...metadata, contentType: 'text/plain' }));
  await assertFails(uploadBytes(objectRef(storage, 'samples/sample1/images/spoof.jpg'), new Uint8Array([1]), { ...metadata, customMetadata: {ownerUid: 'other'} }));
  await assertFails(deleteObject(objectRef(human('other', 'inspector').storage(), path)));
  await assertSucceeds(deleteObject(objectRef(storage, path)));
});


test('explicit stable fish capture evidence is device-owned and diagnostics remain isolated', async () => {
  const db = device();
  const row = { ...reading(), stable: true, mode: 'FISH' };
  await assertSucceeds(set(ref(db, 'telemetry/sensor1'), row));
  await assertSucceeds(set(ref(db, 'readings/stable-fish'), row));
  for (const patch of [{stable:false}, {mode:'SENSOR_TEST'}, {medium:'WATER'}, {mode:null}, {stable:null}]) {
    await assertFails(set(ref(db, 'telemetry/sensor1'), {...row, ...patch}));
  }
  await assertFails(set(ref(device('sensor2'), 'telemetry/sensor1'), row));
  await assertFails(set(ref(human().database(), 'telemetry/sensor1'), row));
  await assertFails(set(ref(env.unauthenticatedContext().database(), 'telemetry/sensor1'), row));
  await assertFails(set(ref(db, 'sensor_tests/sensor1'), {...diagnostic(), mode:'FISH'}));
});

test('confirmed capture provenance is optional, paired, immutable and human-only', async () => {
  const db = human('inspector1').database();
  const row = {
    measurementId:'provenance', createdBy:'inspector1', fishOrSessionId:'FISH001',
    ph:6.5, status:'MODERATE', source:'ESP32 DevKit V1', timestamp:serverTimestamp(),
    deviceId:'sensor1', capturedAt:Date.now() - 1000,
  };
  await assertSucceeds(set(ref(db, 'measurement_history/provenance'), row));
  await assertFails(set(ref(db, 'measurement_history/provenance'), row));
  for (const [i, patch] of [{capturedAt:0}, {capturedAt:Date.now()+60000}, {deviceId:''}, {deviceId:null}, {capturedAt:null}].entries()) {
    await assertFails(set(ref(db, `measurement_history/invalid-${i}`), {...row, measurementId:`invalid-${i}`, ...patch}));
  }
  await assertFails(set(ref(device(), 'measurement_history/provenance-device'), {...row, measurementId:'provenance-device', createdBy:'sensor1'}));
});

test('ESP32 live payload streams successive values to every human role without creating history or diagnostics', async () => {
  const writer = device();
  const live = ph => ({...reading(), ph, stable:true, mode:'FISH'});
  await assertSucceeds(set(ref(writer, 'telemetry/sensor1'), live(6.5)));
  const subscriptions = [];
  try {
    const updates = [];
    for (const role of ['consumer', 'vendor', 'inspector', 'admin']) {
      for (const context of [human(`live-${role}`, role), migratedHuman(`live-migrated-${role}`, role)]) {
        updates.push(new Promise((resolve, reject) => {
          const timer = setTimeout(() => reject(new Error(`No live update for ${role}`)), 8000);
          const cancel = onValue(ref(context.database(), 'telemetry/sensor1'), snapshot => {
            const row = snapshot.val();
            if (row?.ph !== 6.73) return;
            try {
              assert.equal(row.deviceId, 'sensor1');
              assert.equal(row.mode, 'FISH');
              assert.equal(row.stable, true);
              assert.equal(typeof row.timestamp, 'number');
              clearTimeout(timer);
              resolve();
            } catch (error) { clearTimeout(timer); reject(error); }
          }, error => { clearTimeout(timer); reject(error); });
          subscriptions.push(() => { clearTimeout(timer); cancel(); });
        }));
      }
    }
    await assertSucceeds(set(ref(writer, 'telemetry/sensor1'), live(6.73)));
    await Promise.all(updates);
    const reader = human('live-reader').database();
    assert.equal((await get(ref(reader, 'readings'))).exists(), false);
    assert.equal((await get(ref(reader, 'sensor_tests'))).exists(), false);
    await assertFails(set(ref(human('sensor1', 'consumer').database(), 'telemetry/sensor1'), live(6.8)));
    await assertFails(set(ref(writer, 'telemetry/other-device'), live(6.8)));
  } finally {
    for (const cancel of subscriptions) cancel();
  }
});
