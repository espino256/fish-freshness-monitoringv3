const functions = require('firebase-functions/v1');
const { getAuth } = require('firebase-admin/auth');
const { getDatabase } = require('firebase-admin/database');
const { getFirestore, Timestamp } = require('firebase-admin/firestore');
const { initializeApp } = require('firebase-admin/app');
const { toFirestoreTombstone } = require('./inspection_tombstone');

initializeApp();

exports.assignSupabaseAccessClaims = functions.auth.user().onCreate(async (user) => {
  const auth = getAuth();
  const current = await auth.getUser(user.uid);
  const claims = current.customClaims || {};
  // role is the Postgres role expected by Supabase. Keep AquaSense permissions
  // in app_role so existing Firebase rules and device identities stay distinct.
  const existingAppRole = claims.app_role || claims.role;
  if (existingAppRole === 'ph_device' || existingAppRole === 'camera_device') {
    return;
  }
  await auth.setCustomUserClaims(user.uid, {
    ...claims,
    role: 'authenticated',
    app_role: existingAppRole || 'consumer',
  });
});

const protectedInspectionFields = [
  'inspectionId', 'inspectorUid', 'part', 'classification', 'classificationStatus',
  'imageUsable', 'width', 'height', 'modelIdentity', 'modelMappingVerified',
  'inferenceStatus', 'imageSource', 'ph', 'confidence', 'meanHue',
  'meanSaturation', 'meanValue', 'redFraction', 'usableFraction', 'imageStorage',
  'inspectedAt', 'recordSchemaVersion',
];
function sameEvidence(current, expected) {
  const canonical = (value) => {
    if (value === undefined) return null;
    if (value && typeof value.toMillis === 'function') return { timestampMillis: value.toMillis() };
    if (Array.isArray(value)) return value.map(canonical);
    if (value && typeof value === 'object') {
      return Object.fromEntries(Object.keys(value).sort().map((key) => [key, canonical(value[key])]));
    }
    return value;
  };
  return protectedInspectionFields.every((key) =>
    JSON.stringify(canonical(current[key])) === JSON.stringify(canonical(expected[key])));
}

// RTDB remains the system of record. This trusted trigger handles the narrow
// case where an inspection is soft-deleted before its initial Firestore mirror
// was ever created. Clients still cannot create deleted Firestore documents.
exports.mirrorInspectionTombstone = functions.runWith({ failurePolicy: true }).database
  .ref('/visual_inspections/{inspectionId}')
  .onWrite(async (change, context) => {
    if (!change.after.exists()) return null;
    const id = context.params.inspectionId;
    const snapshot = await getDatabase().ref(`/visual_inspections/${id}`).get();
    const row = snapshot.val();
    if (!row || row.isDeleted !== true || row.firestoreSync?.status === 'synced') return null;
    const tombstone = toFirestoreTombstone(id, row, Timestamp);
    if (!tombstone) {
      throw new Error(`Rejected malformed RTDB tombstone ${id}.`);
    }
    const reference = getFirestore().collection('visual_inspections').doc(id);
    await getFirestore().runTransaction(async (transaction) => {
      const currentSnapshot = await transaction.get(reference);
      if (!currentSnapshot.exists) {
        transaction.create(reference, tombstone);
        return;
      }
      const current = currentSnapshot.data();
      if (current.inspectionId !== id || current.inspectorUid !== row.createdBy ||
          !sameEvidence(current, tombstone)) {
        throw new Error(`Tombstone mirror evidence conflict for ${id}.`);
      }
      const currentRevision = Number.isInteger(current.revision) ? current.revision : 1;
      if (row.revision < currentRevision) return;
      if (row.revision === currentRevision) {
        if (current.isDeleted === true && current.deletedBy === tombstone.deletedBy &&
            current.deletedAt?.isEqual?.(tombstone.deletedAt)) return;
        throw new Error(`Equal-revision tombstone conflict for ${id}.`);
      }
      if (current.isDeleted === true) {
        throw new Error(`Refusing to revise an existing tombstone for ${id}.`);
      }
      transaction.update(reference, {
        revision: tombstone.revision,
        updatedAt: tombstone.updatedAt,
        updatedBy: tombstone.updatedBy,
        isDeleted: true,
        deletedAt: tombstone.deletedAt,
        deletedBy: tombstone.deletedBy,
        ...(tombstone.deletionReason === undefined ? {} : { deletionReason: tombstone.deletionReason }),
      });
    });
    await getDatabase().ref(`/visual_inspections/${id}`).transaction((currentRow) => {
      if (!currentRow || currentRow.createdBy !== row.createdBy ||
          currentRow.isDeleted !== true || currentRow.revision !== row.revision) return;
      if (currentRow.firestoreSync?.status === 'synced') return;
      return {
        ...currentRow,
        firestoreSync: {
          status: 'synced',
          syncedAt: Date.now(),
          syncedBy: 'mirrorInspectionTombstone',
        },
      };
    }, undefined, false);
    return null;
  });
