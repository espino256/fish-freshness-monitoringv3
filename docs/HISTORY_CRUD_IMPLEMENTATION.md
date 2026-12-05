# History record management

## Architecture and record types

`WorkspaceData` combines live and persisted ESP32 telemetry, confirmed pH measurements, primary `/visual_inspections` AI inspections, legacy `/analyses`, and device-local records. Realtime Database is authoritative; Firestore mirrors confirmed inspection metadata; Supabase's `fish-inspections` bucket holds private image objects.

## Available actions

History shows View Details for all rows. Hardware telemetry and confirmed pH measurements are view-only in cloud history; their original sensor values are not editable. Legacy analysis is view-only because its record schema has no audited revision operation. Device-local records can be removed from that device. Authorized inspectors/admins can edit metadata on owned cloud AI inspections and soft-delete them. The UI hides unsupported actions, but rules and service-side owner/role checks enforce authorization too.

## Edit and scientific evidence

The metadata editor supports fish/session ID, human observation notes, and an optional confirmed pH measurement association. The association is checked against the same fish/session and owner. Fish part, capture time, original pH reading, image, model identity/output, confidence, mapping status, and inspection ID are preserved. A different fish part or replacement image requires a new inspection through the existing validated TFLite pipeline; the metadata editor does not pretend to reanalyze or replace evidence. Unverified mappings remain the existing validation state.

## Revision and synchronization flow

The RTDB transaction compares `revision` (legacy records default to revision 1), rejects stale edits/deleted records and non-owners, and changes metadata plus `updatedAt`, `updatedBy`, and revision. RTDB remains the commit point. Firestore uses the same document ID and a transaction that verifies ownership, newer revision, and unchanged scientific evidence. Mirror failure is reported as pending/failed and only a UID-scoped retry reference is queued; retry rereads the latest RTDB state. No duplicate inspection is created.

## Deletion and retention

Cloud inspection deletion requires explicit confirmation and creates an audited one-way tombstone (`isDeleted`, `deletedAt`, `deletedBy`, optional reason, revision) plus durable RTDB sync status. Active History, dashboard, analytics, and reports exclude tombstones immediately. Existing Firestore mirrors are advanced through normal authorized revision sync. If the base Firestore document is missing, status remains `pending_admin_reconciliation`; the UI distinguishes that state from successful sync. An authorized operator can use the dry-run-first Admin SDK reconciliation script. That tool checks tombstones by default; `--include-active` opts into missing/stale active mirror reconciliation and only advances metadata revisions when protected evidence matches. No image bytes are deleted; private Supabase objects are retained for audit. Local removal affects only the local device. Hard deletion and bulk deletion are not implemented.

## Rules and production steps

`database.rules.json` applies `app_role` first and falls back to legacy `role` only when it is absent; conflicting device claims deny human shared access. It allows only owner/admin revision updates with immutable inspection evidence, one-way tombstones, and a narrow owner/admin transition of the durable sync marker. The client marker is a progress hint, not proof of a Firestore write. Admin reconciliation checks the actual RTDB and Firestore records and does not skip based on a client marker. Separate databases are not atomic, so RTDB remains authoritative while Firestore catches up. The optional tombstone Cloud Function is not required. Deploy only RTDB and Firestore rules for this workflow; Firebase Storage rules are unrelated to the Supabase image bucket. After approval, deploy `database`, then `firestore:rules`, then release the app. New account claims need a trusted provisioning route if the existing claims function is not already operating; never assign claims in Flutter. Do not run backfill or reconciliation against production without separate review and approval.

Inspection metadata is a shared research workspace for verified project members (inspector, admin, consumer, vendor). Unknown roles and device identities are denied. Firebase Storage image bytes are owner/admin readable; Firestore carries only private object references. Supabase policies and access remain unchanged.

## Manual verification

1. Sign in as a verified inspector and open a cloud AI inspection owned by that account.
2. View details and confirm image, timestamp, fish part, classification, confidence, pH, model, dimensions, source, and storage path are preserved.
3. Edit fish/session ID and human notes; update and confirm the same record ID remains and revision increments. Try an unrelated pH measurement and confirm it is rejected.
4. Confirm the Firestore document mirrors the revision and metadata; simulate/offline a mirror failure and check pending sync status on a later authenticated retry.
5. Soft-delete an inspection, confirm it disappears from active History/statistics/reports, and verify its RTDB tombstone and private image remain.
6. As a consumer or another inspector, confirm edit/delete controls are absent and direct writes are denied by emulator rules.
7. Confirm hardware telemetry, confirmed pH records, legacy analyses, local records, ESP32-CAM capture, Supabase image retrieval, classification safeguards, and exports continue to work.

Automated checks and build status should be recorded in the implementation report for each change set; physical hardware verification is a separate manual check.
