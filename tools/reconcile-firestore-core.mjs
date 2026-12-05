import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const { toFirestoreTombstone } = require('../functions/inspection_tombstone.js');
import { diagnoseBackfillRecord, mapBackfillRecord } from './backfill-mapping.mjs';

const protectedFields = [
  'inspectionId', 'inspectorUid', 'part', 'classification', 'classificationStatus',
  'imageUsable', 'width', 'height', 'modelIdentity', 'modelMappingVerified',
  'inferenceStatus', 'imageSource', 'ph', 'confidence', 'meanHue',
  'meanSaturation', 'meanValue', 'redFraction', 'usableFraction', 'imageStorage',
  'inspectedAt', 'recordSchemaVersion',
];

function comparable(value) {
  if (value === undefined) return null;
  if (value && typeof value.toMillis === 'function') return { timestampMillis: value.toMillis() };
  if (value instanceof Date) return { timestampMillis: value.getTime() };
  if (Array.isArray(value)) return value.map(comparable);
  if (value && typeof value === 'object') {
    return Object.fromEntries(Object.keys(value).sort().map(key => [key, comparable(value[key])]));
  }
  return value;
}

function same(a, b) {
  return JSON.stringify(comparable(a)) === JSON.stringify(comparable(b));
}

export function planTombstoneReconciliation(id, source, existing, Timestamp) {
  const tombstone = toFirestoreTombstone(id, source, Timestamp);
  if (!tombstone) return { action: 'malformed', reason: 'RTDB tombstone failed source validation.' };
  if (!existing) return { action: 'create', data: tombstone, ownerUid: source.createdBy };
  if (existing.inspectionId !== id || existing.inspectorUid !== source.createdBy) {
    return { action: 'conflict', reason: 'Firestore ID or owner conflicts with RTDB.' };
  }
  if (!protectedFields.every(field => same(existing[field], tombstone[field]))) {
    return { action: 'conflict', reason: 'Original scientific evidence differs.' };
  }
  const currentRevision = existing.revision === undefined ? 1 : existing.revision;
  if (!Number.isInteger(currentRevision) || currentRevision < 1) {
    return { action: 'conflict', reason: 'Firestore revision is malformed.' };
  }
  if (currentRevision > source.revision) {
    return { action: 'conflict', reason: 'Firestore contains a newer revision; stale RTDB state was not applied.' };
  }
  if (currentRevision === source.revision) {
    const sameTombstone = existing.isDeleted === true
      && same(existing.deletedBy, tombstone.deletedBy)
      && same(existing.deletedAt, tombstone.deletedAt)
      && same(existing.deletionReason, tombstone.deletionReason)
      && same(existing.updatedBy, tombstone.updatedBy)
      && same(existing.updatedAt, tombstone.updatedAt)
      && ['sessionId', 'notes', 'measurementId'].every(field => same(existing[field], tombstone[field]));
    return sameTombstone
      ? { action: 'already_synced', ownerUid: source.createdBy, revision: source.revision }
      : { action: 'conflict', reason: 'Equal revision contains different deletion or metadata state.' };
  }
  if (existing.isDeleted === true) {
    return { action: 'conflict', reason: 'A Firestore tombstone cannot be revised from older source state.' };
  }
  return {
    action: 'update',
    ownerUid: source.createdBy,
    revision: source.revision,
    patch: {
      revision: tombstone.revision,
      updatedAt: tombstone.updatedAt,
      updatedBy: tombstone.updatedBy,
      isDeleted: true,
      deletedAt: tombstone.deletedAt,
      deletedBy: tombstone.deletedBy,
      ...(tombstone.deletionReason === undefined ? {} : { deletionReason: tombstone.deletionReason }),
      sessionId: tombstone.sessionId,
      notes: tombstone.notes,
      measurementId: tombstone.measurementId,
    },
  };
}

const activeProtectedFields = [
  'inspectionId', 'inspectorUid', 'part', 'classification', 'classificationStatus',
  'imageUsable', 'width', 'height', 'modelIdentity', 'modelMappingVerified',
  'inferenceStatus', 'imageSource', 'ph', 'confidence', 'meanHue',
  'meanSaturation', 'meanValue', 'redFraction', 'usableFraction', 'imageStorage',
  'inspectedAt', 'recordSchemaVersion',
];

export function planActiveInspectionReconciliation(id, source, existing, Timestamp) {
  if (!source || source.isDeleted === true) return { action: 'malformed', reason: 'RTDB source is absent or deleted.' };
  const issues = diagnoseBackfillRecord('visual_inspections', id, source).issues;
  const data = mapBackfillRecord('visual_inspections', id, source, Timestamp);
  if (!data || data.skipped) return { action: 'malformed', reason: `RTDB active record failed validation: ${issues.map(issue => `${issue.field}:${issue.reason}`).join(', ')}` };
  if (!existing) return { action: 'create', data, ownerUid: source.createdBy, revision: data.revision };
  if (existing.inspectionId !== id || existing.inspectorUid !== source.createdBy) return { action: 'conflict', reason: 'Firestore ID or owner conflicts with RTDB.' };
  if (existing.isDeleted === true) return { action: 'conflict', reason: 'Firestore is tombstoned; active RTDB source cannot resurrect it.' };
  if (!activeProtectedFields.every(field => same(existing[field], data[field]))) return { action: 'conflict', reason: 'Original scientific evidence differs.' };
  const currentRevision = existing.revision === undefined ? 1 : existing.revision;
  if (!Number.isInteger(currentRevision) || currentRevision < 1) return { action: 'conflict', reason: 'Firestore revision is malformed.' };
  if (currentRevision > data.revision) return { action: 'conflict', reason: 'Firestore contains a newer revision; stale RTDB state was not applied.' };
  if (currentRevision === data.revision) {
    const matches = ['sessionId', 'notes', 'measurementId'].every(field => same(existing[field], data[field]));
    return matches ? { action: 'already_synced', ownerUid: source.createdBy, revision: data.revision }
      : { action: 'conflict', reason: 'Equal revision contains different metadata.' };
  }
  const updatedAt = timestamp(source.updatedAt, Timestamp);
  if (!updatedAt || typeof source.updatedBy !== 'string' || !source.updatedBy) {
    return { action: 'malformed', reason: 'Newer RTDB revision is missing valid updatedAt/updatedBy audit fields.' };
  }
  return {
    action: 'update', ownerUid: source.createdBy, revision: data.revision,
    patch: {
      revision: data.revision, updatedAt, updatedBy: source.updatedBy,
      sessionId: data.sessionId, notes: data.notes, measurementId: data.measurementId,
    },
  };
}

function timestamp(value, Timestamp) {
  if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0) return null;
  return Timestamp.fromMillis(Math.trunc(value));
}

export async function applyActiveInspectionReconciliation({ firestore, reference, id, source, Timestamp, FieldValue }) {
  let appliedPlan;
  await firestore.runTransaction(async transaction => {
    const snapshot = await transaction.get(reference);
    const plan = planActiveInspectionReconciliation(id, source, snapshot.exists ? snapshot.data() : null, Timestamp);
    appliedPlan = plan;
    if (plan.action === 'create') transaction.create(reference, plan.data);
    else if (plan.action === 'update') {
      const patch = { ...plan.patch };
      for (const field of ['sessionId', 'notes', 'measurementId']) if (patch[field] === undefined) patch[field] = FieldValue.delete();
      transaction.update(reference, patch);
    }
  });
  return appliedPlan;
}

export function reconciliationPatchForSdk(plan, FieldValue) {
  if (plan.action !== 'update') throw new TypeError('Only update plans have a patch.');
  const patch = { ...plan.patch };
  for (const field of ['sessionId', 'notes', 'measurementId']) {
    if (patch[field] === undefined) patch[field] = FieldValue.delete();
  }
  return patch;
}

export async function applyTombstoneReconciliation({
  firestore, reference, id, source, Timestamp, FieldValue,
}) {
  let appliedPlan;
  await firestore.runTransaction(async transaction => {
    const existingSnapshot = await transaction.get(reference);
    const plan = planTombstoneReconciliation(
      id,
      source,
      existingSnapshot.exists ? existingSnapshot.data() : null,
      Timestamp,
    );
    appliedPlan = plan;
    if (plan.action === 'create') transaction.create(reference, plan.data);
    else if (plan.action === 'update') {
      transaction.update(reference, reconciliationPatchForSdk(plan, FieldValue));
    }
  });
  return appliedPlan;
}

export function reconciledSourceRecord(current, expected, serverTimestamp) {
  if (!current || current.createdBy !== expected.createdBy ||
      current.isDeleted !== true || current.revision !== expected.revision) return null;
  if (current.firestoreSync?.status === 'synced') return current;
  return {
    ...current,
    firestoreSync: {
      status: 'synced',
      syncedAt: serverTimestamp,
      syncedBy: 'admin_sdk_reconciliation',
    },
  };
}
