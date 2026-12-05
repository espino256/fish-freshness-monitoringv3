# Cloud Firestore integration

## Architecture and authority

Firebase Authentication is the identity and custom-claim authority. Realtime Database is the primary source for user profiles, inspection metadata, confirmed measurement history, live ESP32 telemetry, and device connectivity. Supabase private Storage (`fish-inspections`) remains the owner of image bytes. Cloud Firestore is a secondary structured mirror for profiles, confirmed visual inspections, and confirmed measurements. It is not a second authentication system and it is not an independent validation of client-created RTDB values.

```mermaid
flowchart LR
  Auth[Firebase Auth and custom claims]
  App[Flutter client]
  RTDB[(Realtime Database primary)]
  FS[(Cloud Firestore mirror)]
  SB[(Private Supabase image bucket)]
  ESP[ESP32 pH telemetry]
  Auth --> App
  App -->|profile / inspection / confirmed measurement| RTDB
  App -->|only after RTDB confirmation| FS
  App -->|verified JPEG bytes| SB
  ESP -->|live telemetry and readings| RTDB
  RTDB -->|realtime dashboard| App
```

## File dependency map

- `main.dart` initializes the existing Firebase app once from `firebase_options.dart`.
- `firebase_service.dart` owns existing auth/session integration and wires Firestore profile reconciliation into the current registration service.
- `registration_service.dart` preserves Auth creation and RTDB profile creation; a Firestore mirror failure is non-blocking and queued.
- `cloud_history_service.dart` verifies Supabase image storage, saves primary inspection metadata to RTDB, then mirrors the confirmed RTDB record.
- `ph_measurement_history_service.dart` saves the confirmed measurement in RTDB, then mirrors it. It writes the Auth UID to the RTDB row to preserve owner identity for retries.
- `firestore_sync_service.dart` maps primary records, enforces current UID before writes, writes deterministic document IDs, stores only pending UID/collection/ID references, and retries after authentication.
- `database.rules.json` validates the new `createdBy` measurement field. `firestore.rules` secures the secondary collections. These are separate rule systems.
- `supabase_storage_service.dart` remains the only image-byte storage service.

## Registration and login

```mermaid
sequenceDiagram
  participant U as User
  participant A as Firebase Auth
  participant R as RTDB
  participant F as Firestore
  U->>A: Create/sign in using existing flow
  A-->>U: Existing Firebase UID
  U->>R: Create profile if absent
  R-->>U: Confirmed profile
  U->>F: Create users/{uid} with permitted fields
  Note over U,F: On login, profile is reconciled from Auth plus the own RTDB profile.
  F-->>U: Confirmed or queued for UID-bound retry
```

Auth remains successful when only the mirror fails. On authenticated app-shell creation, the client reconciles an existing own profile and retries that UID's pending references. If a profile lacks an RTDB creation timestamp, it is not synthesized; profile reconciliation waits for valid primary data.

## Inspection flow

```mermaid
sequenceDiagram
  participant C as Camera / AI screen
  participant S as Supabase private Storage
  participant R as Realtime Database
  participant F as Firestore
  C->>C: Validate image and preserve classification safeguards
  C->>S: Upload JPEG and verify stored bytes/hash
  S-->>C: Private object metadata
  C->>R: Save inspection with deterministic ID
  R-->>C: Confirm primary record
  C->>R: Read authoritative server timestamp
  C->>F: Create visual_inspections/{same ID}
  alt Mirror succeeds
    F-->>C: Firestore synchronization completed
  else Mirror fails
    C->>C: Persist only UID + collection + record ID for retry
    Note over C: Primary RTDB record and image remain saved
  end
```

The mirror never contains image bytes, signed URLs, public URLs, or secrets. Fresh, Moderate, Spoiled, and the separate Unable to classify validation state are retained. Uncertain/unverified results are never converted to a freshness class.

## Measurement flow

Confirmed historical measurements are written once by the existing inspector flow. New RTDB rows carry `createdBy` so Firestore retries can verify owner identity. The ESP32 `/telemetry` and `/readings` streams remain RTDB-only; the app does not mirror every sensor update.

## Client-side Spark-plan boundary

This implementation needs no Cloud Functions deployment or billing upgrade. A client holding valid Auth/custom claims writes both databases; Firestore rules enforce owner/role boundaries but cannot independently prove the corresponding RTDB record exists. Thus Firestore is a client-generated mirror, not a server-attested copy. RTDB and Firestore writes are not atomic. Firestore offline writes may be queued by the SDK; the app's own retry queue stores only references and re-reads the source record after sign-in. Local queue loss or uninstall can leave an RTDB-only record. Retry is safe and deterministic; conflicting Firestore documents are not overwritten.

For strict server-authoritative synchronization, a future trusted backend (for example, a paid Cloud Functions plan or a separately operated service) should consume RTDB events and write Firestore with Admin SDK credentials. It is intentionally not part of this Spark-compatible change.

## Emulator and rule work

`firestore.rules` is configured in `firebase.json` for local testing. From `tools`, run `npm run test:rules`. This starts only local Database, Firestore, and Storage emulators and runs rule-unit tests. No deployment occurs. Production rule deployment is an explicit separate operator action and has not been run.

## Remaining Firebase Console work

1. Confirm the default Firestore database exists in `fish-freshness-monitor` and is in the expected region.
2. Confirm Authentication custom claims are assigned only through the trusted existing admin process.
3. Review the local Firestore rules and run emulator tests before an authorized deployment.
4. Build and run the app with the existing Firebase configuration, then verify a test account's allowed profile and an inspector's test records in both databases.

No production write, deployment, billing change, or physical hardware action was performed as part of local implementation.
