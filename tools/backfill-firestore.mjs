import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getDatabase } from 'firebase-admin/database';
import { getFirestore, Timestamp } from 'firebase-admin/firestore';
import { diagnoseBackfillRecord, mapBackfillRecord } from './backfill-mapping.mjs';

const projectId = process.env.GOOGLE_CLOUD_PROJECT;
const databaseURL = process.env.FIREBASE_DATABASE_URL;
const apply = process.argv.includes('--apply');
const pageSize = Number(process.env.FIRESTORE_BACKFILL_PAGE_SIZE ?? 200);
const diagnosticIds = process.argv.includes('--diagnose')
  ? process.argv.slice(process.argv.indexOf('--diagnose') + 1).filter(value => !value.startsWith('--'))
  : [];
if (!projectId || !databaseURL) {
  throw new Error('Set GOOGLE_CLOUD_PROJECT and FIREBASE_DATABASE_URL before running.');
}
if (!Number.isInteger(pageSize) || pageSize < 1 || pageSize > 450) {
  throw new Error('FIRESTORE_BACKFILL_PAGE_SIZE must be from 1 to 450.');
}

initializeApp({ credential: applicationDefault(), projectId, databaseURL });
const database = getDatabase();
const firestore = getFirestore();
const totals = { scanned: 0, wouldCreate: 0, created: 0, existing: 0, conflicts: 0, staleCopies: 0, skippedDeleted: 0, malformed: 0 };

function comparable(value) {
  if (value === undefined) return null;
  if (value && typeof value.toMillis === 'function') return { millis: value.toMillis() };
  if (value instanceof Date) return { millis: value.getTime() };
  if (Array.isArray(value)) return value.map(comparable);
  if (value && typeof value === 'object') return Object.fromEntries(Object.keys(value).sort().map(key => [key, comparable(value[key])]));
  return value;
}

if (diagnosticIds.length) {
  for (const id of diagnosticIds) {
    const snapshot = await database.ref(`visual_inspections/${id}`).get();
    if (!snapshot.exists()) {
      console.log(JSON.stringify({ id, issues: [{ field: '$record', reason: 'not_found' }] }));
      continue;
    }
    const { issues, warnings } = diagnoseBackfillRecord('visual_inspections', id, snapshot.val());
    console.log(JSON.stringify({ id, issues, warnings }));
  }
  process.exit(0);
}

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

for (const collection of ['users', 'visual_inspections', 'measurement_history']) {
  for await (const [id, value] of pages(collection)) {
    totals.scanned++;
    // Use a fresh authoritative snapshot rather than the earlier page result.
    const sourceRef = database.ref(`${collection}/${id}`);
    const sourceSnapshot = await sourceRef.get();
    const currentValue = sourceSnapshot.val();
    const issues = diagnoseBackfillRecord(collection, id, currentValue).issues;
    const warnings = diagnoseBackfillRecord(collection, id, currentValue).warnings;
    if (warnings.length) console.log(`LEGACY ${collection}/${id} ${JSON.stringify(warnings)}`);
    if (collection === 'visual_inspections' && currentValue?.isDeleted === true) {
      totals.skippedDeleted++;
      console.log(`SKIP deleted ${collection}/${id}`);
      continue;
    }
    const data = mapBackfillRecord(collection, id, currentValue, Timestamp);
    if (!data) {
      totals.malformed++;
      console.log(`SKIP malformed ${collection}/${id} ${JSON.stringify(issues)}`);
      continue;
    }
    const ref = firestore.collection(collection).doc(id);
    const prior = await ref.get();
    if (prior.exists) {
      const current = prior.data();
      const sourceRevision = data.revision ?? 1;
      const firestoreRevision = current.revision ?? 1;
      const protectedMatch = Object.entries(data).filter(([field]) => !(collection === 'users' && field === 'updatedAt')).every(([field, expected]) =>
        JSON.stringify(comparable(current[field])) === JSON.stringify(comparable(expected)));
      if (collection === 'visual_inspections' && current.isDeleted === true) {
        totals.conflicts++;
        console.log(`CONFLICT ${collection}/${id}: Firestore is deleted while RTDB source is active; no resurrection attempted.`);
      } else if (collection === 'visual_inspections' && firestoreRevision !== sourceRevision) {
        totals.staleCopies++;
        console.log(`STALE COPY ${collection}/${id}: RTDB revision=${sourceRevision}, Firestore revision=${firestoreRevision}; no overwrite attempted.`);
      } else if (!protectedMatch) {
        totals.conflicts++;
        console.log(`CONFLICT ${collection}/${id}: deterministic ID exists with different mapped fields; no overwrite attempted.`);
      } else {
        totals.existing++;
        console.log(`EXISTING MATCH ${collection}/${id}`);
      }
      continue;
    }
    if (apply) {
      try {
        await ref.create(data);
        totals.created++;
        // Cross-database transactions are unavailable. Detect an edit/delete
        // racing the create and report it for explicit reconciliation.
        const afterSnapshot = await sourceRef.get();
        const after = mapBackfillRecord(collection, id, afterSnapshot.val(), Timestamp);
        if (!after || JSON.stringify(after) !== JSON.stringify(data)) {
          console.log(`STALE ACTIVE COPY ${collection}/${id}: RTDB changed during create; preserve both records and reconcile before release.`);
        }
      } catch (error) {
        if (error.code === 6 || error.code === 'already-exists') {
          totals.existing++;
          console.log(`SKIP concurrent conflict ${collection}/${id}`);
          continue;
        }
        throw error;
      }
    } else {
      totals.wouldCreate++;
    }
  }
}
console.log(`${apply ? 'APPLY' : 'DRY RUN'} complete: ${JSON.stringify(totals)}`);
