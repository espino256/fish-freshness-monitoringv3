import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { planActiveInspectionReconciliation, planTombstoneReconciliation, reconciledSourceRecord } from './reconcile-firestore-core.mjs';
import { mapBackfillRecord } from './backfill-mapping.mjs';

class TestTimestamp {
  constructor(millis) { this.millis = millis; }
  toMillis() { return this.millis; }
}
const Timestamp = { fromMillis: millis => new TestTimestamp(millis) };
const source = (overrides = {}) => ({
  createdBy: 'inspector-owner', part: 'gills', classification: 'Moderate',
  modelMappingVerified: true, imageUsable: true, width: 640, height: 480,
  experimentalModel: 'aquasense_gills_model.tflite', inferenceStatus: 'completed',
  imageSource: 'esp32cam', timestamp: 1700000000000, revision: 2,
  updatedAt: 1700000002000, updatedBy: 'authorized-admin',
  isDeleted: true, deletedAt: 1700000002000, deletedBy: 'authorized-admin',
  deletionReason: 'duplicate capture',
  imageStorage: {
    provider: 'supabase', bucket: 'fish-inspections',
    objectPath: 'inspector-owner/gills/inspection-1.jpg', contentType: 'image/jpeg',
    sizeBytes: 2000, sha256: 'a'.repeat(64),
  },
  ...overrides,
});

test('missing Firestore document plans a tombstone with RTDB owner, not acting admin', () => {
  const plan = planTombstoneReconciliation('inspection-1', source(), null, Timestamp);
  assert.equal(plan.action, 'create');
  assert.equal(plan.data.isDeleted, true);
  assert.equal(plan.data.inspectorUid, 'inspector-owner');
  assert.equal(plan.data.deletedBy, 'authorized-admin');
  assert.equal(plan.data.revision, 2);
});

test('older active Firestore revision plans an audited tombstone update', () => {
  const record = source();
  const active = {
    ...planTombstoneReconciliation('inspection-1', record, null, Timestamp).data,
    revision: 1, isDeleted: false,
  };
  const plan = planTombstoneReconciliation('inspection-1', record, active, Timestamp);
  assert.equal(plan.action, 'update');
  assert.equal(plan.patch.inspectorUid, undefined);
  assert.equal(plan.patch.revision, 2);
  assert.equal(plan.patch.isDeleted, true);
});

test('duplicate reconciliation is idempotent', () => {
  const record = source();
  const tombstone = planTombstoneReconciliation('inspection-1', record, null, Timestamp).data;
  assert.equal(planTombstoneReconciliation('inspection-1', record, tombstone, Timestamp).action, 'already_synced');
});

test('newer Firestore revision, owner conflict, changed evidence, and resurrection are rejected', () => {
  const record = source();
  const base = planTombstoneReconciliation('inspection-1', record, null, Timestamp).data;
  assert.equal(planTombstoneReconciliation('inspection-1', record, { ...base, revision: 3 }, Timestamp).action, 'conflict');
  assert.equal(planTombstoneReconciliation('inspection-1', record, { ...base, inspectorUid: 'other-owner' }, Timestamp).action, 'conflict');
  assert.equal(planTombstoneReconciliation('inspection-1', record, { ...base, confidence: 0.1 }, Timestamp).action, 'conflict');
  assert.equal(planTombstoneReconciliation('inspection-1', record, { ...base, revision: 1, isDeleted: true }, Timestamp).action, 'conflict');
});

test('invalid tombstone source is rejected and script never hard-deletes images or records', async () => {
  assert.equal(planTombstoneReconciliation('inspection-1', source({ isDeleted: false }), null, Timestamp).action, 'malformed');
  const script = await readFile(new URL('./reconcile-firestore.mjs', import.meta.url), 'utf8');
  assert.match(script, /process\.argv\.includes\('--apply'\)/);
  assert.match(script, /applicationDefault\(\)/);
  assert.match(script, /applyTombstoneReconciliation/);
  assert.doesNotMatch(script, /\.delete\(\)|deleteObject|signedUrl|GOOGLE_APPLICATION_CREDENTIALS=.*json/);
});

test('RTDB reconciliation marker is monotonic and owner/revision bound', () => {
  const current = source({ firestoreSync: { status: 'pending_admin_reconciliation' } });
  const marked = reconciledSourceRecord(current, {
    createdBy: 'inspector-owner', revision: 2, isDeleted: true,
  }, 1700000003000);
  assert.equal(marked.firestoreSync.status, 'synced');
  assert.equal(marked.firestoreSync.syncedBy, 'admin_sdk_reconciliation');
  assert.equal(reconciledSourceRecord(current, {
    createdBy: 'different-owner', revision: 2, isDeleted: true,
  }, 1700000003000), null);
  assert.equal(reconciledSourceRecord(current, {
    createdBy: 'inspector-owner', revision: 3, isDeleted: true,
  }, 1700000003000), null);
  assert.equal(reconciledSourceRecord(marked, {
    createdBy: 'inspector-owner', revision: 2, isDeleted: true,
  }, 1700000004000), marked);
});

test('ordinary backfill and tombstone reconciliation preserve the same scientific evidence mapping', () => {
  const record = source({ isDeleted: false, updatedAt: undefined, updatedBy: undefined,
    deletedAt: undefined, deletedBy: undefined, deletionReason: undefined });
  const active = mapBackfillRecord('visual_inspections', 'inspection-1', record, Timestamp);
  const deletedSource = source();
  const deleted = planTombstoneReconciliation('inspection-1', deletedSource, null, Timestamp).data;
  for (const field of ['inspectionId', 'inspectorUid', 'part', 'classification', 'classificationStatus',
    'imageUsable', 'width', 'height', 'modelIdentity', 'modelMappingVerified', 'inferenceStatus',
    'imageSource', 'ph', 'confidence', 'imageStorage', 'inspectedAt', 'recordSchemaVersion']) {
    assert.deepEqual(deleted[field], active[field], `${field} mapping differed`);
  }
  assert.equal(deleted.revision, deletedSource.revision);
});

test('reconciliation always inspects actual Firestore state instead of trusting RTDB synced marker', async () => {
  const runner = await readFile(new URL('./reconcile-firestore.mjs', import.meta.url), 'utf8');
  assert.match(runner, /const isDeleted = source\.isDeleted === true/);
  assert.doesNotMatch(runner, /source\.firestoreSync\?\.status\s*===\s*['"]synced['"]\s*\)\s*continue/);
  assert.match(runner, /planTombstoneReconciliation\(id, source, existingSnapshot\.exists \? existingSnapshot\.data\(\) : null/);
});

test('active reconciliation permits only monotonic metadata revisions and refuses evidence changes or resurrection', () => {
  const record = source({ isDeleted: false, deletedAt: undefined, deletedBy: undefined,
    updatedAt: 1700000002000, updatedBy: 'inspector-owner', revision: 2 });
  const expected = mapBackfillRecord('visual_inspections', 'inspection-1', record, Timestamp);
  const older = { ...expected, revision: 1, notes: 'old note' };
  assert.equal(planActiveInspectionReconciliation('inspection-1', record, null, Timestamp).action, 'create');
  const update = planActiveInspectionReconciliation('inspection-1', record, older, Timestamp);
  assert.equal(update.action, 'update');
  assert.equal(update.patch.revision, 2);
  assert.equal(planActiveInspectionReconciliation('inspection-1', record, { ...older, confidence: 0.1 }, Timestamp).action, 'conflict');
  assert.equal(planActiveInspectionReconciliation('inspection-1', record, { ...older, revision: 3 }, Timestamp).action, 'conflict');
  assert.equal(planActiveInspectionReconciliation('inspection-1', record, { ...older, isDeleted: true }, Timestamp).action, 'conflict');
});
