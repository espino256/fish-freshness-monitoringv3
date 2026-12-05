import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
import { after, before, beforeEach, test } from 'node:test';
import { initializeTestEnvironment, assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, updateDoc, deleteDoc } from 'firebase/firestore';
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { toFirestoreTombstone } = require('../functions/inspection_tombstone.js');

let env;
const firestoreEndpoint = process.env.FIRESTORE_EMULATOR_HOST;
const firestoreUrl = firestoreEndpoint
  ? new URL(`http://${firestoreEndpoint}`)
  : null;
before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-aquasense',
    firestore: {
      host: firestoreUrl?.hostname.replace(/^\[|\]$/g, '') ?? '127.0.0.1',
      port: Number(process.env.FIRESTORE_EMULATOR_PORT ?? firestoreUrl?.port ?? 39742),
      rules: await readFile(new URL('../firestore.rules', import.meta.url), 'utf8'),
    },
  });
});
beforeEach(async () => env.clearFirestore());
after(async () => env?.cleanup());

const user = (uid, role = 'inspector', email = `${uid}@example.com`) =>
  env.authenticatedContext(uid, { email, email_verified: true, app_role: role, role: 'authenticated' }).firestore();
const claimsUser = (uid, claims) => env.authenticatedContext(uid, claims).firestore();
const profile = (uid, email = `${uid}@example.com`) => ({
  uid, email, displayName: 'Inspector', createdAt: new Date(), updatedAt: new Date(),
});
const inspection = (uid, id = 'inspection_1') => ({
  inspectionId: id, inspectorUid: uid, part: 'gills', classification: 'Unable to classify', classificationStatus: 'unclassified',
  imageUsable: true, width: 640, height: 480, modelIdentity: 'aquasense_gills_model.tflite',
  inferenceStatus: 'completed', imageSource: 'esp32cam', recordSchemaVersion: 1,
  revision: 1,
  inspectedAt: new Date(), confidence: 0.8,
  imageStorage: {
    provider: 'supabase', bucket: 'fish-inspections', objectPath: `${uid}/gills/${id}.jpg`,
    contentType: 'image/jpeg', sizeBytes: 1000, sha256: 'a'.repeat(64),
  },
});
const measurement = (uid, id = 'measurement_1') => ({
  measurementId: id, inspectorUid: uid, fishOrSessionId: 'fish-01', ph: 6.5,
  status: 'UNVERIFIED', source: 'ESP32 DevKit V1', measuredAt: new Date(), recordSchemaVersion: 1,
});

test('profile owner can create/read own profile but cannot claim roles or edit/delete', async () => {
  const db = user('alice');
  await assertSucceeds(setDoc(doc(db, 'users/alice'), profile('alice')));
  await assertSucceeds(getDoc(doc(db, 'users/alice')));
  await assertFails(getDoc(doc(db, 'users/bob')));
  await assertFails(setDoc(doc(db, 'users/alice'), { ...profile('alice'), app_role: 'admin' }));
  await assertFails(updateDoc(doc(db, 'users/alice'), { app_role: 'admin' }));
  await assertFails(setDoc(doc(user('bob'), 'users/alice'), profile('alice')));
});

test('only inspector can create immutable, owner-bound inspection mirror records', async () => {
  const db = user('alice');
  await assertSucceeds(setDoc(doc(db, 'visual_inspections/inspection_1'), inspection('alice')));
  await assertFails(setDoc(doc(db, 'visual_inspections/inspection_1'), inspection('alice')));
  await assertFails(setDoc(doc(db, 'visual_inspections/spoof'), inspection('bob', 'spoof')));
  await assertFails(updateDoc(doc(db, 'visual_inspections/inspection_1'), { inspectorUid: 'bob' }));
  await assertSucceeds(setDoc(doc(user('viewer', 'consumer'), 'visual_inspections/no-role'), inspection('viewer', 'no-role')));
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(), 'visual_inspections/anonymous'), inspection('anonymous', 'anonymous')));
  await assertFails(getDoc(doc(user('reader', 'consumer'), 'visual_inspections/inspection_1')));
});

test('optional role claims are safe and device claims always deny human access', async () => {
  const members = [
    claimsUser('app-only', { email_verified: true, app_role: 'inspector' }),
    claimsUser('role-only', { email_verified: true, role: 'inspector' }),
    claimsUser('both', { email_verified: true, app_role: 'inspector', role: 'authenticated' }),
  ];
  for (let index = 0; index < members.length; index++) {
    await assertSucceeds(setDoc(doc(members[index], `visual_inspections/claims_${index}`), inspection(['app-only', 'role-only', 'both'][index], `claims_${index}`)));
  }
  for (const [uid, claims] of [
    ['neither', { email_verified: true }],
    ['device-human', { email_verified: true, app_role: 'inspector', role: 'ph_device' }],
    ['human-device', { email_verified: true, app_role: 'camera_device', role: 'inspector' }],
    ['unverified', { email_verified: false, app_role: 'inspector' }],
  ]) {
    const db = claimsUser(uid, claims);
    await assertFails(setDoc(doc(db, `visual_inspections/${uid}`), inspection(uid, uid)));
    await assertFails(getDoc(doc(db, 'visual_inspections/claims_0')));
  }
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(), 'visual_inspections/anon'), inspection('anon', 'anon')));
});

test('inspection metadata revisions are owner-bound, immutable and soft-deleted once', async () => {
  const db = user('alice');
  const reference = doc(db, 'visual_inspections/revision_1');
  await assertSucceeds(setDoc(reference, inspection('alice', 'revision_1')));
  await assertSucceeds(updateDoc(reference, {
    sessionId: 'fish-02', notes: 'human observation', revision: 2,
    updatedAt: new Date(), updatedBy: 'alice', isDeleted: false,
  }));
  await assertFails(updateDoc(doc(user('bob'), 'visual_inspections/revision_1'), {
    notes: 'cross-user edit', revision: 3, updatedAt: new Date(), updatedBy: 'bob',
  }));
  await assertFails(updateDoc(reference, {
    classification: 'Spoiled', revision: 3, updatedAt: new Date(), updatedBy: 'alice',
  }));
  await assertFails(updateDoc(reference, {
    isDeleted: true, deletedAt: 'not-a-time', deletedBy: 'alice',
    revision: 3, updatedAt: new Date(), updatedBy: 'alice',
  }));
  await assertSucceeds(updateDoc(reference, {
    isDeleted: true, deletedAt: new Date(), deletedBy: 'alice',
    revision: 3, updatedAt: new Date(), updatedBy: 'alice',
  }));
  await assertFails(updateDoc(reference, {
    isDeleted: false, revision: 4, updatedAt: new Date(), updatedBy: 'alice',
  }));
  await assertFails(setDoc(reference, inspection('alice', 'revision_1')));
});

test('admin may revise another owner record without changing scientific evidence', async () => {
  const reference = doc(user('owner'), 'visual_inspections/admin_revision');
  await assertSucceeds(setDoc(reference, inspection('owner', 'admin_revision')));
  const adminDb = user('admin', 'admin');
  await assertSucceeds(updateDoc(doc(adminDb, 'visual_inspections/admin_revision'), {
    notes: 'reviewed', revision: 2, updatedAt: new Date(), updatedBy: 'admin',
  }));
  await assertFails(updateDoc(doc(user('other'), 'visual_inspections/admin_revision'), {
    notes: 'cross owner', revision: 3, updatedAt: new Date(), updatedBy: 'other',
  }));
  for (const patch of [
    { confidence: 0.1 },
    { imageStorage: { ...inspection('owner', 'admin_revision').imageStorage, sha256: 'b'.repeat(64) } },
    { imageStorage: { ...inspection('owner', 'admin_revision').imageStorage, objectPath: 'owner/eyes/admin_revision.jpg' } },
  ]) {
    await assertFails(updateDoc(doc(adminDb, 'visual_inspections/admin_revision'), {
      ...patch, revision: 3, updatedAt: new Date(), updatedBy: 'admin',
    }));
  }
  await assertFails(deleteDoc(doc(adminDb, 'visual_inspections/admin_revision')));
});

test('legacy missing revision and isDeleted fields allow safe monotonic metadata update', async () => {
  const reference = doc(user('legacy'), 'visual_inspections/legacy');
  await env.withSecurityRulesDisabled(async (context) => {
    const legacy = inspection('legacy', 'legacy');
    delete legacy.revision;
    await setDoc(doc(context.firestore(), 'visual_inspections/legacy'), legacy);
  });
  await assertSucceeds(updateDoc(reference, {
    notes: 'legacy edit', revision: 2, updatedAt: new Date(), updatedBy: 'legacy',
  }));
  await assertFails(updateDoc(reference, {
    notes: 'stale retry', revision: 2, updatedAt: new Date(), updatedBy: 'legacy',
  }));
});

test('classification consistency requires verified mapping for official classes and preserves legacy inconclusive', async () => {
  const db = user('classifier');
  const verifiedFresh = { ...inspection('classifier', 'fresh'), classification: 'Fresh', classificationStatus: 'classified', modelMappingVerified: true };
  await assertSucceeds(setDoc(doc(db, 'visual_inspections/fresh'), verifiedFresh));
  await assertFails(setDoc(doc(db, 'visual_inspections/unverified'), {
    ...inspection('classifier', 'unverified'), classification: 'Moderate', classificationStatus: 'classified', modelMappingVerified: false,
  }));
  await assertFails(setDoc(doc(db, 'visual_inspections/status-mismatch'), {
    ...inspection('classifier', 'status-mismatch'), classification: 'Spoiled', classificationStatus: 'unclassified', modelMappingVerified: true,
  }));
  await assertSucceeds(setDoc(doc(db, 'visual_inspections/legacy-inconclusive'), {
    ...inspection('classifier', 'legacy-inconclusive'), classification: 'Inconclusive', classificationStatus: 'unclassified',
  }));
  await assertFails(setDoc(doc(db, 'visual_inspections/arbitrary-tombstone'), {
    ...inspection('classifier', 'arbitrary-tombstone'), isDeleted: true,
    deletedBy: 'classifier', deletedAt: new Date(), updatedBy: 'classifier', updatedAt: new Date(),
  }));
});

test('deletion before initial Firestore sync maps only an audited tombstone', () => {
  const Timestamp = { fromMillis: (millis) => ({ millis }) };
  const row = {
    ...inspection('alice', 'inspection_1'), part: 'gills', experimentalModel: 'gills.tflite',
    imageSource: 'esp32cam', timestamp: 1000, createdBy: 'alice', modelMappingVerified: true,
    classification: 'Fresh', revision: 2, isDeleted: true, updatedBy: 'alice',
    updatedAt: 2000, deletedAt: 2000, deletedBy: 'alice', deletionReason: 'duplicate capture',
  };
  const mapped = toFirestoreTombstone('inspection_1', row, Timestamp);
  assert.equal(mapped.isDeleted, true);
  assert.notEqual(mapped.isDeleted, false);
  assert.equal(mapped.inspectorUid, 'alice');
  assert.equal(mapped.classificationStatus, 'classified');
  assert.equal(mapped.revision, 2);
  assert.equal(toFirestoreTombstone('inspection_1', { ...row, revision: 1 }, Timestamp), null);
  assert.equal(toFirestoreTombstone('inspection_1', { ...row, modelMappingVerified: false }, Timestamp), null);
});

test('measurement mirror is inspector-only, immutable, and UID-bound', async () => {
  const db = user('alice');
  await assertSucceeds(setDoc(doc(db, 'measurement_history/measurement_1'), measurement('alice')));
  await assertFails(setDoc(doc(db, 'measurement_history/measurement_1'), measurement('alice')));
  await assertFails(setDoc(doc(db, 'measurement_history/spoof'), measurement('bob', 'spoof')));
  await assertSucceeds(setDoc(doc(user('viewer', 'consumer'), 'measurement_history/no-role'), measurement('viewer', 'no-role')));
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(), 'measurement_history/anonymous'), measurement('anonymous', 'anonymous')));
});

test('unknown collections and invalid classifications or image paths are denied', async () => {
  const db = user('alice');
  await assertFails(setDoc(doc(db, 'devices/camera1'), { ownerUid: 'alice' }));
  await assertFails(setDoc(doc(db, 'visual_inspections/bad-class'), { ...inspection('alice', 'bad-class'), classification: 'Moderately Fresh' }));
  await assertFails(setDoc(doc(db, 'visual_inspections/bad-path'), {
    ...inspection('alice', 'bad-path'),
    imageStorage: { ...inspection('alice', 'bad-path').imageStorage, objectPath: 'someone-else/gills/x.jpg' },
  }));
  await assertFails(setDoc(doc(db, 'measurement_history/bad-ph'), { ...measurement('alice', 'bad-ph'), ph: 15 }));
});
