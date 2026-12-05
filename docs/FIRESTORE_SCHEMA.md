# Firestore mirror schema

Realtime Database remains authoritative. Firestore is a secondary, client-written mirror. All client IDs reuse RTDB IDs; all writes are create-only and deterministic. A matching existing document counts as already mirrored; a conflicting one is left unchanged and remains an error.

## `users/{firebaseUid}`

| Field | Type | Source |
| --- | --- | --- |
| `uid` | string | Firebase Auth UID; document ID must match |
| `email` | string | Firebase Auth / RTDB profile |
| `displayName` | string, optional | Firebase Auth / RTDB profile |
| `createdAt` | timestamp | RTDB profile creation timestamp |
| `updatedAt` | timestamp | Firestore mirror operation |

The client never writes passwords, tokens, requested roles, or custom claims. Users may read their own profile; only create is permitted from clients.

## `visual_inspections/{realtimeDatabaseInspectionId}`

| Field | Type | Source |
| --- | --- | --- |
| `inspectionId`, `inspectorUid` | string | RTDB key and `createdBy` |
| `part`, `classification`, `classificationStatus`, `imageUsable` | string, string, classified/unclassified, bool | RTDB label and its validation state |
| `width`, `height` | integer | Validated image dimensions |
| `modelIdentity`, `inferenceStatus`, `imageSource` | string | Existing inspection record |
| `modelMappingVerified` | bool, optional | Only if an authoritative source supplies it |
| `confidence`, `ph` | number, optional | Stored finite values only |
| `sessionId` | string, optional | Actual association only |
| `meanHue`, `meanSaturation`, `meanValue`, `redFraction`, `usableFraction` | number, optional | Finite image measurements only |
| `imageStorage` | map | Supabase provider, private bucket, object path, content type, size, SHA-256; no URLs |
| `inspectedAt` | timestamp, required | Original RTDB inspection timestamp |
| `recordSchemaVersion` | integer | `1` |
| `revision` | integer | RTDB revision; defaults to `1` for historical records |
| `notes`, `measurementId` | string, optional | Human notes and verified association only |
| `updatedAt`, `updatedBy` | timestamp, string, optional | Audit data for approved metadata revisions |
| `isDeleted`, `deletedAt`, `deletedBy`, `deletionReason` | bool/timestamp/string, optional | Soft-delete tombstone; image bytes are retained |

New class labels are Fresh, Moderate, Spoiled, or the validation state Unable to classify. Legacy inconclusive labels remain unchanged during administrative backfill; rules cannot fabricate a classification. The Firestore field is a mirror, not an independently verified inference.

## Backfill diagnostics, legacy data, and races

`tools/backfill-firestore.mjs` is dry-run by default and creates deterministic documents only with the explicit `--apply` flag. It rereads each RTDB row immediately before planning a create, validates owner and revision, skips deleted rows, uses Firestore `create()` to prevent duplicates/overwrites, and rereads RTDB after a create to report a concurrent change as `STALE ACTIVE COPY`. RTDB and Firestore do not support a shared transaction; run production backfills in a controlled maintenance window, then review stale-copy reports and reconcile before releasing writes. Do not automatically delete a raced Firestore document.

Malformed inspection diagnostics report only the record ID, field path, and stable reason code. The targeted read-only command is `node .\tools\backfill-firestore.mjs --diagnose ID [ID...]`. Legacy records with missing mapping verification may be represented only if their original classification is unverified/legacy; the mapper preserves original values, marks them `classificationStatus: unclassified`, omits missing verification/confidence, and never promotes them to a verified freshness class. Missing ownership, timestamp, or required image/model metadata is not inferred; the record remains in RTDB and is skipped pending a separately reviewed migration.

## Realtime Database authorization precedence

For verified human access, `app_role` is authoritative when present; legacy `role` is consulted only when `app_role` is absent. Claims containing a device identity in either field are denied human shared reads. Inspection, measurement, and analysis writes require the selected role to be inspector/admin (analyses and measurements remain owner-bound); consumer/vendor roles receive the existing shared-workspace reads only. pH device writes require a consistent pH-device identity and remain restricted to their own telemetry/readings. Neither profiles nor app code can assign claims. The trusted workstation helper is `tools/set-role.mjs`, which uses ADC and preserves other claims; registration never grants inspector/admin.

Client-written RTDB `firestoreSync` is a progress hint, not proof that Firestore contains the corresponding revision. Backfill and reconciliation reread the actual Firestore document and compare ID, owner, revision, tombstone state, and protected evidence; neither skips solely because RTDB says `synced`. A stale retry cannot resurrect a tombstone or replace a newer revision. When sync fails, RTDB stays authoritative and the local queue stores only a user-scoped record reference.

## Recovery and production verification

Before approved writes, retain a backup of current RTDB and Firestore records using an authorized backup procedure, review dry-run diagnostics, and use a controlled maintenance window. Backfill never updates existing Firestore documents. For a stale active copy, pause writes and compare the Firestore and RTDB record by ID and revision; resolve only with a reviewed Admin SDK reconciliation plan. For tombstones, use `tools/reconcile-firestore.mjs` dry-run first; conflicts remain untouched. After an approved write, rerun dry-run and confirm zero unexplained malformed/conflict/stale statuses, then manually verify representative owner, revision, protected image reference, deletion state, History visibility, and export counts. RTDB tombstones and Supabase image objects are retained; recovery must not hard-delete scientific evidence.

## `measurement_history/{realtimeDatabaseMeasurementId}`

| Field | Type | Source |
| --- | --- | --- |
| `measurementId`, `inspectorUid` | string | RTDB key and `createdBy` |
| `fishOrSessionId` | string | User-provided actual session ID |
| `ph` | number | Confirmed measurement in `[0,14]` |
| `status`, `source` | string | Existing measurement values |
| `measuredAt` | timestamp | Confirmed RTDB server timestamp |
| `recordSchemaVersion` | integer | `1` |

Raw `/telemetry` and `/readings` are not mirrored. There is no `devices` collection because the current persistent device source is live RTDB state, not a user-owned device configuration record.

## `firestore.rules`

Rules allow profile reads by owner and verified human reads of inspection/measurement history. Inspection creation is inspector/admin only; narrowly scoped metadata revisions require owner or admin, monotonically increasing revisions, server audit timestamps, and immutable inference/image evidence. A one-way soft-delete marker is allowed, while hard deletion and measurement/device updates remain denied. Claim fields are never assigned by application profile writes.
