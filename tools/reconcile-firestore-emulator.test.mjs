import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { deleteApp, initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { applyActiveInspectionReconciliation, applyTombstoneReconciliation } from './reconcile-firestore-core.mjs';

const emulator = process.env.FIRESTORE_EMULATOR_HOST;
let app;
let firestore;
const ids = ['spark-missing-base', 'spark-repeat', 'spark-older-mirror', 'spark-active-revision'];

before(async () => {
  if (!emulator) return;
  app = initializeApp({ projectId: 'demo-aquasense' }, 'spark-reconcile-test');
  const [host, port] = emulator.split(':');
  firestore = getFirestore(app);
  firestore.settings({ host, port: Number(port), ssl: false });
});

after(async () => {
  if (firestore) {
    await Promise.all(ids.map(id => firestore.collection('visual_inspections').doc(id).delete()));
  }
  if (app) await deleteApp(app);
});

function record(id, overrides = {}) {
  return {
    createdBy: 'owner-uid', part: 'gills', classification: 'Unable to classify',
    imageUsable: true, width: 640, height: 480,
    experimentalModel: 'aquasense_gills_model.tflite', inferenceStatus: 'completed',
    imageSource: 'esp32cam', timestamp: 1700000000000, revision: 2,
    updatedAt: 1700000002000, updatedBy: 'admin-uid',
    isDeleted: true, deletedAt: 1700000002000, deletedBy: 'admin-uid',
    firestoreSync: { status: 'pending_admin_reconciliation' },
    imageStorage: {
      provider: 'supabase', bucket: 'fish-inspections',
      objectPath: `owner-uid/gills/${id}.jpg`, contentType: 'image/jpeg',
      sizeBytes: 2000, sha256: 'a'.repeat(64),
    },
    ...overrides,
  };
}

async function reconcile(id, source) {
  const reference = firestore.collection('visual_inspections').doc(id);
  return applyTombstoneReconciliation({
    firestore, reference, id, source, Timestamp, FieldValue,
  });
}

test('Admin SDK active reconciliation applies newer metadata only and preserves evidence', { skip: !emulator }, async () => {
  const id = ids[3];
  const source = record(id, {
    classification: 'Unable to classify', isDeleted: false,
    deletedAt: undefined, deletedBy: undefined, deletionReason: undefined,
    firestoreSync: undefined, revision: 2, notes: 'updated note', updatedBy: 'owner-uid',
  });
  const reference = firestore.collection('visual_inspections').doc(id);
  const { mapBackfillRecord } = await import('./backfill-mapping.mjs');
  const active = mapBackfillRecord('visual_inspections', id, { ...source, revision: 1, notes: 'old note' }, Timestamp);
  await reference.create(active);
  const result = await applyActiveInspectionReconciliation({ firestore, reference, id, source, Timestamp, FieldValue });
  assert.equal(result.action, 'update');
  const saved = (await reference.get()).data();
  assert.equal(saved.revision, 2);
  assert.equal(saved.notes, 'updated note');
  assert.equal(saved.confidence, source.confidence);
  assert.equal(saved.isDeleted, undefined);
});

test('Admin SDK reconciliation creates missing base as deleted and retry is idempotent', {
  skip: !emulator,
}, async () => {
  const first = await reconcile(ids[0], record(ids[0]));
  assert.equal(first.action, 'create');
  const saved = (await firestore.collection('visual_inspections').doc(ids[0]).get()).data();
  assert.equal(saved.isDeleted, true);
  assert.equal(saved.inspectorUid, 'owner-uid');
  assert.equal(saved.deletedBy, 'admin-uid');
  const second = await reconcile(ids[0], record(ids[0]));
  assert.equal(second.action, 'already_synced');
});

test('Admin SDK reconciliation advances an older active mirror without changing evidence', {
  skip: !emulator,
}, async () => {
  const id = ids[2];
  const source = record(id);
  const createPlan = await reconcile(ids[1], record(ids[1]));
  assert.equal(createPlan.action, 'create');
  const fresh = (await firestore.collection('visual_inspections').doc(ids[1]).get()).data();
  const active = { ...fresh, inspectionId: id, revision: 1, isDeleted: false };
  active.imageStorage = { ...fresh.imageStorage, objectPath: `owner-uid/gills/${id}.jpg` };
  await firestore.collection('visual_inspections').doc(id).create(active);
  const result = await reconcile(id, source);
  assert.equal(result.action, 'update');
  const saved = (await firestore.collection('visual_inspections').doc(id).get()).data();
  assert.equal(saved.isDeleted, true);
  assert.equal(saved.revision, 2);
  assert.equal(saved.inspectorUid, 'owner-uid');
  assert.equal(saved.imageStorage.sha256, 'a'.repeat(64));
});
