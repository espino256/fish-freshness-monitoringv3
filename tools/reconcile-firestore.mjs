import { applicationDefault, initializeApp } from 'firebase-admin/app';
import { getDatabase, ServerValue } from 'firebase-admin/database';
import { FieldValue, getFirestore, Timestamp } from 'firebase-admin/firestore';
import { applyActiveInspectionReconciliation, applyTombstoneReconciliation, planActiveInspectionReconciliation, planTombstoneReconciliation, reconciledSourceRecord } from './reconcile-firestore-core.mjs';

const projectId = process.env.GOOGLE_CLOUD_PROJECT;
const databaseURL = process.env.FIREBASE_DATABASE_URL;
const apply = process.argv.includes('--apply');
const includeActive = process.argv.includes('--include-active');
const pageSize = Number(process.env.FIRESTORE_RECONCILE_PAGE_SIZE ?? 200);
if (!projectId || !databaseURL) {
  throw new Error('Set GOOGLE_CLOUD_PROJECT and FIREBASE_DATABASE_URL before running.');
}
if (!Number.isInteger(pageSize) || pageSize < 1 || pageSize > 450) {
  throw new Error('FIRESTORE_RECONCILE_PAGE_SIZE must be from 1 to 450.');
}

initializeApp({ credential: applicationDefault(), projectId, databaseURL });
const database = getDatabase();
const firestore = getFirestore();
const totals = {
  scanned: 0, activeSkipped: 0, wouldCreate: 0, wouldUpdate: 0,
  alreadySynced: 0, reconciled: 0, malformed: 0, conflicts: 0,
  statusPending: 0,
};

async function* pages(path) {
  let lastKey;
  while (true) {
    let query = database.ref(path).orderByKey().limitToFirst(pageSize);
    if (lastKey) query = query.startAt(lastKey).limitToFirst(pageSize + 1);
    const snapshot = await query.get();
    const rows = snapshot.val();
    if (!rows || typeof rows !== 'object') return;
    const keys = Object.keys(rows).sort();
    const page = lastKey ? keys.filter(key => key !== lastKey) : keys;
    for (const id of page) yield [id, rows[id]];
    if (keys.length <= pageSize || page.length === 0) return;
    lastKey = keys.at(-1);
  }
}

async function markRtdbSynchronized(id, ownerUid, revision) {
  const reference = database.ref(`visual_inspections/${id}`);
  const result = await reference.transaction(current => {
    return reconciledSourceRecord(
      current,
      { createdBy: ownerUid, revision, isDeleted: true },
      ServerValue.TIMESTAMP,
    );
  }, undefined, false);
  if (result.committed) return true;
  const latest = (await reference.get()).val();
  return latest?.createdBy === ownerUid && latest?.isDeleted === true &&
    latest?.revision === revision && latest?.firestoreSync?.status === 'synced';
}

for await (const [id, source] of pages('visual_inspections')) {
  totals.scanned++;
  if (!source || typeof source !== 'object') {
    totals.activeSkipped++;
    continue;
  }
  const isDeleted = source.isDeleted === true;
  if (!isDeleted && !includeActive) { totals.activeSkipped++; continue; }
  const reference = firestore.collection('visual_inspections').doc(id);
  if (!apply) {
    const existingSnapshot = await reference.get();
    const plan = isDeleted
      ? planTombstoneReconciliation(id, source, existingSnapshot.exists ? existingSnapshot.data() : null, Timestamp)
      : planActiveInspectionReconciliation(id, source, existingSnapshot.exists ? existingSnapshot.data() : null, Timestamp);
    if (plan.action === 'malformed') {
      totals.malformed++;
      console.log(`SKIP malformed ${isDeleted ? 'tombstone' : 'active inspection'} ${id}: ${plan.reason}`);
    } else if (plan.action === 'conflict') {
      totals.conflicts++;
      console.log(`CONFLICT ${id}: ${plan.reason}`);
    } else if (plan.action === 'create') {
      totals.wouldCreate++;
      console.log(`DRY RUN create ${isDeleted ? 'tombstone' : 'active mirror'} ${id} owner=${plan.ownerUid} revision=${source.revision ?? 1}`);
    } else if (plan.action === 'update') {
      totals.wouldUpdate++;
      console.log(`DRY RUN update ${isDeleted ? 'tombstone' : 'active mirror'} ${id} owner=${plan.ownerUid} revision=${source.revision ?? 1}`);
    } else {
      totals.alreadySynced++;
      console.log(`ALREADY SYNCED ${id} owner=${plan.ownerUid} revision=${plan.revision}`);
    }
    continue;
  }

  try {
    const latestSnapshot = await database.ref(`visual_inspections/${id}`).get();
    const latest = latestSnapshot.val();
    if (!latest || latest.createdBy !== source.createdBy || latest.revision !== source.revision || latest.isDeleted !== source.isDeleted) {
      totals.conflicts++;
      console.log(`CONFLICT ${id}: RTDB source changed during scan; rerun dry-run.`);
      continue;
    }
    const appliedPlan = isDeleted ? await applyTombstoneReconciliation({
      firestore,
      reference,
      id,
      source: latest,
      Timestamp,
      FieldValue,
    }) : await applyActiveInspectionReconciliation({ firestore, reference, id, source: latest, Timestamp, FieldValue });
    if (appliedPlan.action === 'malformed') {
      totals.malformed++;
      console.log(`SKIP malformed ${isDeleted ? 'tombstone' : 'active inspection'} ${id}: ${appliedPlan.reason}`);
      continue;
    }
    if (appliedPlan.action === 'conflict') {
      totals.conflicts++;
      console.log(`CONFLICT ${id}: ${appliedPlan.reason}`);
      continue;
    }
    if (appliedPlan.action === 'already_synced') totals.alreadySynced++;
    else totals.reconciled++;
    const marked = isDeleted
      ? await markRtdbSynchronized(id, appliedPlan.ownerUid ?? latest.createdBy, latest.revision)
      : true;
    if (!marked) {
      totals.statusPending++;
      console.log(`RECONCILED ${id}; Firestore is current but RTDB status remains pending. Rerun safely.`);
    } else {
      console.log(`${appliedPlan.action === 'already_synced' ? 'ALREADY SYNCED' : 'RECONCILED'} ${id} owner=${latest.createdBy} revision=${latest.revision ?? 1}`);
    }
  } catch (error) {
    totals.conflicts++;
    console.log(`CONFLICT ${id}: transaction failed (${error.code ?? error.name ?? 'unknown'}).`);
  }
}

console.log(`${apply ? 'APPLY' : 'DRY RUN'} complete: ${JSON.stringify(totals)}`);
