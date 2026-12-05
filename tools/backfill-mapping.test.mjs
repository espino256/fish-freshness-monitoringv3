import assert from 'node:assert/strict';
import { test } from 'node:test';
import { readFile } from 'node:fs/promises';
import { diagnoseBackfillRecord, mapBackfillRecord } from './backfill-mapping.mjs';

const Timestamp = { fromMillis: millis => ({ millis }) };
const inspection = (overrides = {}) => ({
  createdBy: 'owner-1', part: 'gills', classification: 'Moderate',
  modelMappingVerified: true, imageUsable: true, width: 640, height: 480,
  experimentalModel: 'aquasense_gills_model.tflite', inferenceStatus: 'completed',
  imageSource: 'esp32cam', timestamp: 1700000000000, revision: 4,
  imageStorage: {
    provider: 'supabase', bucket: 'fish-inspections', objectPath: 'owner-1/gills/id-1.jpg',
    contentType: 'image/jpeg', sizeBytes: 2048, sha256: 'a'.repeat(64),
  },
  ...overrides,
});

test('backfill preserves id, owner, timestamp, revision and private object reference only', () => {
  const mapped = mapBackfillRecord('visual_inspections', 'id-1', inspection(), Timestamp);
  assert.equal(mapped.inspectionId, 'id-1');
  assert.equal(mapped.inspectorUid, 'owner-1');
  assert.deepEqual(mapped.inspectedAt, { millis: 1700000000000 });
  assert.equal(mapped.revision, 4);
  assert.equal(mapped.imageStorage.objectPath, 'owner-1/gills/id-1.jpg');
  assert.equal(JSON.stringify(mapped).includes('signed'), false);
  assert.equal(JSON.stringify(mapped).includes('bytes'), false);
});

test('backfill skips tombstones and never invents a measurement owner', () => {
  assert.deepEqual(mapBackfillRecord('visual_inspections', 'id-1', inspection({ isDeleted: true }), Timestamp), { skipped: 'deleted' });
  assert.equal(mapBackfillRecord('measurement_history', 'measurement-1', {
    timestamp: 1700000000000, fishOrSessionId: 'fish-1', ph: 6.5, status: 'OK', source: 'sensor',
  }, Timestamp), null);
});

test('backfill preserves legacy Inconclusive and rejects unverified official labels', () => {
  const legacy = mapBackfillRecord('visual_inspections', 'legacy', inspection({
    classification: 'Inconclusive', modelMappingVerified: false,
    imageStorage: undefined,
  }), Timestamp);
  assert.equal(legacy.classification, 'Inconclusive');
  assert.equal(legacy.classificationStatus, 'unclassified');
  assert.equal(mapBackfillRecord('visual_inspections', 'bad', inspection({ modelMappingVerified: false }), Timestamp), null);
});

test('backfill stays dry-run by default and never updates existing documents', async () => {
  const source = await readFile(new URL('./backfill-firestore.mjs', import.meta.url), 'utf8');
  assert.match(source, /const apply = process\.argv\.includes\('--apply'\)/);
  assert.match(source, /ref\.create\(data\)/);
  assert.match(source, /if \(prior\.exists\)/);
  assert.doesNotMatch(source, /ref\.set\(data\)|ref\.update\(/);
  assert.match(source, /await sourceRef\.get\(\)/);
  assert.match(source, /STALE ACTIVE COPY/);
  assert.match(source, /ref\.create\(data\)/);
});

test('diagnostics name exact sanitized inspection fields and reasons', () => {
  const { issues } = diagnoseBackfillRecord('visual_inspections', 'legacy-1', inspection({
    createdBy: undefined, timestamp: 'unknown', modelMappingVerified: undefined,
    confidence: 1.4, imageStorage: { provider: 'public', sha256: 'secret-value' },
  }));
  assert.deepEqual(issues.map(issue => `${issue.field}:${issue.reason}`), [
    'createdBy:missing_record_ownership',
    'timestamp:invalid_timestamp',
    'modelMappingVerified:missing_model_mapping_verification',
    'confidence:invalid_confidence',
    'imageStorage.provider:invalid_image_storage_metadata',
    'imageStorage.bucket:invalid_image_storage_metadata',
    'imageStorage.contentType:invalid_image_storage_metadata',
    'imageStorage.objectPath:invalid_image_storage_metadata',
    'imageStorage.sizeBytes:invalid_image_storage_metadata',
    'imageStorage.sha256:invalid_image_storage_metadata',
  ]);
  assert.doesNotMatch(JSON.stringify(issues), /secret-value|owner-1/);
});

test('legacy unverified result remains available but is not classified as verified', () => {
  const legacy = mapBackfillRecord('visual_inspections', 'legacy', inspection({
    classification: 'Inconclusive', modelMappingVerified: undefined,
    inferenceStatus: 'qualityRejected', imageStorage: undefined,
  }), Timestamp);
  assert.equal(legacy.classification, 'Inconclusive');
  assert.equal(legacy.classificationStatus, 'unclassified');
  assert.equal(legacy.modelMappingVerified, undefined);
  assert.equal(legacy.confidence, undefined);
});
