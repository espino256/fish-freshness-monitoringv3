# Firestore synchronization and backfill guide

## Verify the package and app flow

The project uses `cloud_firestore: ^7.0.0`, resolved alongside the existing Firebase Core 5, Auth 7, and RTDB 13 dependencies. Firebase is initialized once by the existing application setup; the integration uses `FirebaseFirestore.instance` and the same authenticated Firebase session.

After the primary RTDB save is confirmed, the app writes a Firestore document using the same record ID. Initial documents are create-only; inspection metadata revisions use a narrow transaction path. Matching initial documents are accepted as already synchronized. Conflicting content is never overwritten. Failures are shown/logged as pending; local storage retains only `{actorUid, collection, id}`. On the next authenticated app session for that same UID, the app rereads RTDB and verifies record ownership. An owner may sync their record; an admin may sync another owner's record using current verified custom claims. A different account cannot process the queue entry. The Supabase image and RTDB record are retained if Firestore is unavailable.

Registration performs Auth, then RTDB profile creation, then best-effort Firestore profile creation. Existing users are reconciled from their own RTDB profile on login. A missing/unusable primary profile timestamp is not invented.

## Local security tests

Requirements: Node/npm, Firebase CLI available on PATH, and Java for the Firestore emulator. From PowerShell:

```powershell
Set-Location .\tools
npm ci
npm run test:rules
```

`npm run test:rules` runs the existing RTDB/Storage rules tests plus Firestore rules tests inside local emulators. It targets `demo-aquasense`, not production. Do not substitute the production project ID for rule tests.

## Existing data backfill

The script is dry-run by default. It uses Firebase Admin SDK Application Default Credentials and requires the project/database identifiers. From PowerShell, in the repository root:

```powershell
gcloud auth application-default login
$env:GOOGLE_CLOUD_PROJECT = 'fish-freshness-monitor'
$env:FIREBASE_DATABASE_URL = 'https://fish-freshness-monitor-default-rtdb.asia-southeast1.firebasedatabase.app'
node .\tools\backfill-firestore.mjs
```

For field-level validation only (read-only and limited to the supplied inspection IDs), run `node .\tools\backfill-firestore.mjs --diagnose -P7MRmVFajX3AXBPAMJl -P7PUPEpqumX0Psekhvu`. Output includes only ID, field path, reason code, and non-blocking legacy warnings; it never prints source field values, credentials, tokens, or image content. A production diagnosis was not run as part of local implementation.

Review the dry-run counts and every `SKIP` line, confirm the target project/database and existing Firestore conflicts, then obtain the required administrative approval before any production write. Only then run:

```powershell
node .\tools\backfill-firestore.mjs --apply
```

`--apply` is intentionally not executed by this implementation. `--apply` creates documents only; preexisting Firestore documents are skipped and never overwritten. Pagination uses RTDB key ordering and bounded pages. The script does not delete RTDB records or print credentials.

### Backfill mapping and safe skips

- `/users/{uid}` maps only if the existing profile has an email and actual numeric `createdAt`.
- `/visual_inspections/{id}` maps existing metadata and Supabase object references, without moving image bytes or changing classification labels.
- `/measurement_history/{id}` maps only rows with a valid timestamp and existing `createdBy`. Older measurements without trusted ownership are skipped; the script does not assign ownership to the operator.
- Malformed source records and conflicting destination documents are reported and skipped. Review skips manually before an approved migration.

Firebase Auth accounts that lack `/users/{uid}` cannot be safely enumerated/reconciled from client-visible data. An administrator must compare Firebase Authentication users with RTDB profiles using a trusted Admin SDK environment, verify ownership and actual account metadata, then create missing profiles through an approved procedure. Never import passwords or tokens.

## Troubleshooting

- **Permission denied on profile:** ensure the user is signed in and the Firestore profile email matches the current Auth email; profile creation does not assign roles.
- **Permission denied on inspection/measurement:** refresh the Auth token and verify the existing trusted `inspector` or `admin` custom claim and verified email.
- **RTDB measurement denied:** deploy only after approval the updated `database.rules.json`, which requires `createdBy == auth.uid` for new measurement rows. Existing rows remain readable.
- **Mirror pending:** inspect `firestore_pending_sync_v1` only through app diagnostics; retry occurs on a later authenticated launch. Confirm RTDB primary data remains present.
- **Conflict:** do not delete or overwrite automatically. Compare the deterministic record ID and source data, then reconcile under an approved administrative process.
- **Emulator fails to start:** check Java and Firebase CLI versions, ports 9000/8080/9199, and run `npm ci` under `tools`.

Realtime Database remains the live telemetry system of record. Firestore contains historical mirrors only; this avoids duplicating each high-frequency ESP32 update.

### Inspection revisions and tombstones

Realtime Database remains authoritative. The client updates only the existing AI inspection's fish/session ID, human notes, and verified pH association with an RTDB transaction that checks the expected revision and owner. Capture time, measured pH, image reference, model, output, confidence, and record ID are immutable in this editor. The transaction increments `revision`, records `updatedAt`/`updatedBy`, then mirrors the confirmed record by deterministic inspection ID. Firestore transaction checks owner, identity, expected newer revision, and protected evidence before updating the same document. A failed mirror queues only the authenticated user's record reference; retry re-reads the latest RTDB state, so it cannot replay an old payload.

Cloud deletion is a one-way `isDeleted` tombstone with `deletedAt`, `deletedBy`, optional reason, incremented revision, and durable RTDB `firestoreSync.status=pending_admin_reconciliation`. Active History, dashboard, analytics, and reports filter the RTDB tombstone immediately. If a Firestore base document exists, the signed-in owner or admin advances it through the normal revision transaction, then marks the RTDB sync state `synced`. If Firestore has no base document, client rules deny tombstone creation and the UI reports that authorized admin reconciliation is required. No Cloud Function is needed for the Spark workflow. The separate Admin SDK reconciliation script transactionally creates/advances the Firestore tombstone and marks the RTDB status synced. If Firestore commits but the RTDB status update fails, rerunning the script is idempotent. Network interruption or logout leaves the source tombstone pending; the local retry queue is only an optimization. Separate databases are not atomic, so RTDB is authoritative and Firestore can lag. The optional `mirrorInspectionTombstone` Cloud Function remains available for a future Blaze deployment, but the Flutter app and Spark reconciliation process do not call it. The ordinary backfill script skips tombstoned rows. The private Supabase image remains retained; no cleanup is attempted.

### Spark reconciliation commands (not executed)

Run these from PowerShell on an authorized administrative workstation. ADC is used; do not download or copy service-account JSON into the app or repository. The first command is read-only and is the default:

```powershell
Set-Location 'C:\Users\JohnL_HCK\Downloads\fish-freshness-monitoring-updated\fish-freshness-monitoring-main'
gcloud auth application-default login
$env:GOOGLE_CLOUD_PROJECT = 'fish-freshness-monitor'
$env:FIREBASE_DATABASE_URL = 'https://fish-freshness-monitor-default-rtdb.asia-southeast1.firebasedatabase.app'
node .\tools\reconcile-firestore.mjs
```

Review every `CONFLICT`, `SKIP`, and proposed action. After separate explicit approval for Firestore/RTDB writes, run:

```powershell
node .\tools\reconcile-firestore.mjs --apply
```

This script never hard-deletes records or deletes Supabase images. By default it processes RTDB tombstones only. `--include-active` opts into validating and reconciling active mirrors too: it can create a missing mirror or advance an older revision only when all protected evidence matches and RTDB has valid audit metadata. Active Firestore tombstones, newer revisions, owner/evidence conflicts, and malformed sources remain pending for manual review. Both modes reread RTDB just before Firestore transactions and use Firestore transactions; source changes observed during the scan are refused. Cross-database transactions are unavailable, so use a controlled maintenance window.

### Claims, legacy revisions and shared access

Firestore rules read optional `app_role` and `role` claims with safe defaults and reject any identity carrying a device role. Inspection and measurement metadata are readable by verified inspector, admin, consumer, and vendor project members as the application's shared research workspace; unknown roles are denied. Image access remains owner/admin restricted in Firebase Storage, and Supabase's private bucket policies remain unchanged. Legacy Firestore rows without `revision` or `isDeleted` are treated as revision 1 and active for the first valid update. Client writes cannot assign claims; role assignment remains server-controlled.

Rules validate field shape, class/status consistency, and `modelMappingVerified`; they cannot independently prove that client-supplied inference output came from a particular TFLite asset. Unverified outputs must remain unclassified in the application pipeline. Historical `Inconclusive` values are retained and represented as unclassified, never converted to an official freshness class.

### Spark deployment order (not executed)

After emulator validation and separate release approval, deploy only the Firebase rules the client needs; do not use unrestricted `firebase deploy`:

```powershell
Set-Location 'C:\Users\JohnL_HCK\Downloads\fish-freshness-monitoring-updated\fish-freshness-monitoring-main'
firebase deploy --only database --project fish-freshness-monitor
firebase deploy --only firestore:rules --project fish-freshness-monitor
```

The RTDB rules persist and gate the reconciliation marker; Firestore rules continue to reject arbitrary client-created tombstones. Do not deploy `storage.rules` for the Supabase image workflow and do not deploy Cloud Functions for this Spark release. Then release the app. Afterward, run reconciliation only as a separate approved operation. For ordinary history backfill, dry-run with `node .\tools\backfill-firestore.mjs`; only after separate approval use `node .\tools\backfill-firestore.mjs --apply`. Neither production command has been run.

The existing `assignSupabaseAccessClaims` function is preserved as unrelated code and is not deployed in this sequence. If it is not already operating, new accounts will not receive automatic custom roles on Spark; a trusted admin must provision claims with the existing `npm run role -- UID consumer|vendor|inspector` tool using ADC. Do not assign inspector/admin claims from Flutter.

### Exact PowerShell operator commands (not run)

```powershell
Set-Location 'C:\Users\JohnL_HCK\Downloads\fish-freshness-monitoring-updated\fish-freshness-monitoring-main'
# Use the already-configured ADC credential; only run login if it is not present:
gcloud auth application-default login
$env:GOOGLE_CLOUD_PROJECT = 'fish-freshness-monitor'
$env:FIREBASE_DATABASE_URL = 'https://fish-freshness-monitor-default-rtdb.asia-southeast1.firebasedatabase.app'
# Read-only, sanitized failure reasons for the two skipped records:
node .\tools\backfill-firestore.mjs --diagnose -P7MRmVFajX3AXBPAMJl -P7PUPEpqumX0Psekhvu
# Read-only dry runs:
node .\tools\backfill-firestore.mjs
node .\tools\reconcile-firestore.mjs
node .\tools\reconcile-firestore.mjs --include-active
```

After rule review/approval only, deploy the rules separately:

```powershell
firebase deploy --only database --project fish-freshness-monitor
firebase deploy --only firestore:rules --project fish-freshness-monitor
```

After a separate approval for production data writes only:

```powershell
node .\tools\backfill-firestore.mjs --apply
node .\tools\reconcile-firestore.mjs --apply
# Only when active mirror reconciliation is explicitly needed and approved:
node .\tools\reconcile-firestore.mjs --apply --include-active
```

Role assignment remains an explicit trusted-admin action, never a registration action:

```powershell
Push-Location .\tools
npm.cmd run role -- FIREBASE_UID inspector
Pop-Location
```

Run the Flutter app locally with the existing Supabase configuration:

```powershell
flutter run --dart-define-from-file=supabase/.env
```
