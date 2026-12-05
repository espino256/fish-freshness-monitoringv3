import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { before, after, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { ref, get, set, update, query, orderByChild, equalTo, serverTimestamp } from 'firebase/database';
import { doc, getDoc, getDocs, collection, query as fsQuery, where, setDoc, updateDoc } from 'firebase/firestore';
let env;
const endpoint = name => {
  const url = new URL(`http://${process.env[name]}`);
  return { host: url.hostname, port: Number(url.port) };
};
before(async () => {
  env = await initializeTestEnvironment({ projectId: 'demo-aquasense',
    database: { ...endpoint('FIREBASE_DATABASE_EMULATOR_HOST'), rules: await readFile('../database.rules.json', 'utf8') },
    firestore: { ...endpoint('FIRESTORE_EMULATOR_HOST'), rules: await readFile('../firestore.rules', 'utf8') },
  });
});
beforeEach(async () => { await env.clearDatabase(); await env.clearFirestore(); });
after(async () => env?.cleanup());
const human = (uid, role) => env.authenticatedContext(uid, {
  email_verified: true, role: 'authenticated', app_role: role === 'super_admin' ? 'admin' : role,
  ...(role === 'super_admin' ? { super_admin: true } : {}),
});
const inspection = (uid, id) => ({
  createdBy: uid, part: 'gills', classification: 'Inconclusive', imageUsable: true,
  width: 4, height: 4, experimentalModel: 'gills.tflite', inferenceStatus: 'modelUnavailable',
  timestamp: serverTimestamp(), revision: 1, isDeleted: false, imageSource: 'gallery',
  imageStorage: { provider: 'supabase', bucket: 'fish-inspections', objectPath: `${uid}/gills/${id}.jpg`,
    contentType: 'image/jpeg', sizeBytes: 1024, sha256: 'a'.repeat(64) },
});
const measurement = (uid, id) => ({ createdBy: uid, measurementId: id, fishOrSessionId: 'FISH01',
  ph: 6.5, status: 'UNVERIFIED', source: 'Manual Entry', timestamp: serverTimestamp() });
const mirror = (uid, id) => ({ inspectionId: id, inspectorUid: uid, part: 'gills',
  classification: 'Inconclusive', classificationStatus: 'unclassified', imageUsable: true,
  width: 4, height: 4, modelIdentity: 'gills.tflite', inferenceStatus: 'modelUnavailable',
  imageSource: 'gallery', inspectedAt: new Date(), revision: 1, recordSchemaVersion: 1 });

for (const role of ['consumer', 'vendor', 'inspector', 'admin', 'super_admin']) {
  test(`${role}: own inspection, manual measurement and mirror; hardware/admin restrictions`, async () => {
    const ctx = human(role, role), db = ctx.database(), fs = ctx.firestore();
    await assertSucceeds(getDoc(doc(fs, 'visual_inspections/own'))); // missing ID probe for idempotent create
    await assertSucceeds(set(ref(db, 'visual_inspections/own'), inspection(role, 'own')));
    await assertSucceeds(set(ref(db, 'measurement_history/manual'), measurement(role, 'manual')));
    await assertSucceeds(setDoc(doc(fs, 'visual_inspections/own'), mirror(role, 'own')));
    await assertSucceeds(get(query(ref(db, 'visual_inspections'), orderByChild('createdBy'), equalTo(role))));
    await assertSucceeds(getDocs(fsQuery(collection(fs, 'visual_inspections'), where('inspectorUid', '==', role))));
    await assertFails(set(ref(db, 'visual_inspections/own'), inspection(role, 'own')));
    await assertFails(update(ref(db, 'visual_inspections/own'), { createdBy: 'another' }));
    await assertFails(updateDoc(doc(fs, 'visual_inspections/own'), { inspectorUid: 'another' }));
    for (const path of ['telemetry/device', 'readings/fake', 'sensor_tests/device']) {
      await assertFails(set(ref(db, path), { deviceId: role, ph: 6.5, adcRaw: 2048,
        measuredVoltage: 1.65, timestamp: serverTimestamp() }));
    }
    if (role === 'consumer' || role === 'vendor') await assertFails(set(ref(db, 'stations/lab/name'), 'Attack'));
  });
}

test('private evidence is unavailable through parent reads or another owner; admin review remains', async () => {
  const alice = human('alice', 'consumer');
  await set(ref(alice.database(), 'visual_inspections/private'), inspection('alice', 'private'));
  await setDoc(doc(alice.firestore(), 'visual_inspections/private'), mirror('alice', 'private'));
  const bob = human('bob', 'vendor');
  await assertFails(get(ref(bob.database(), 'visual_inspections')));
  await assertFails(get(ref(bob.database(), 'visual_inspections/private')));
  await assertFails(get(query(ref(bob.database(), 'visual_inspections'), orderByChild('createdBy'), equalTo('alice'))));
  await assertFails(getDoc(doc(bob.firestore(), 'visual_inspections/private')));
  await assertFails(getDocs(collection(bob.firestore(), 'visual_inspections')));
  await assertSucceeds(get(ref(human('admin', 'admin').database(), 'visual_inspections/private')));
  await assertSucceeds(getDoc(doc(human('admin', 'admin').firestore(), 'visual_inspections/private')));
  await assertSucceeds(get(ref(bob.database(), 'telemetry'))); // deliberately shared monitoring
});

test('anonymous, unverified, no-role and both devices cannot create human evidence', async () => {
  const contexts = [env.unauthenticatedContext(),
    env.authenticatedContext('unverified', { email_verified: false, role: 'authenticated', app_role: 'consumer' }),
    env.authenticatedContext('none', { email_verified: true }),
    ...['ph_device', 'camera_device'].map(role => env.authenticatedContext(role, { role, app_role: role })),
    env.authenticatedContext('mixed', { email_verified: true, role: 'ph_device', app_role: 'consumer' }),
  ];
  for (const ctx of contexts) {
    await assertFails(set(ref(ctx.database(), 'visual_inspections/denied'), inspection('denied', 'denied')));
    await assertFails(set(ref(ctx.database(), 'measurement_history/denied'), measurement('denied', 'denied')));
    await assertFails(setDoc(doc(ctx.firestore(), 'visual_inspections/denied'), mirror('denied', 'denied')));
  }
});
