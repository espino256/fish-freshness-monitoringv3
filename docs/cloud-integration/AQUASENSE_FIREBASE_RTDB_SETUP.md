# Firebase RTDB and Firestore setup

Firebase project: fish-freshness-monitor.
RTDB: https://fish-freshness-monitor-default-rtdb.asia-southeast1.firebasedatabase.app
Primary structured store: RTDB. Mirror: Firestore.

Exact deployable files: database.rules.json and firestore.rules in the project
root. Legacy Firebase Storage evidence rules remain storage.rules, unchanged.
The complete pre-change source rules are in docs/cloud-integration/rollback/.
These source snapshots are not guaranteed to equal current deployed rules.
Export deployed rules before any approved deployment.

Ordinary verified human inspection and measurement writes now accept all four
existing roles. Existing owner, revision, schema, immutable evidence, soft-delete,
attribution and station restrictions remain. No human telemetry/readings writes
were introduced. /users, /sensor_tests, /stations, /station_sessions, /attributions,
/support_tickets and /admin_audit retain their existing restrictions.

Inspection, measurement and legacy-analysis parent queries require createdBy
filtering, except for authorized admins. Child reads permit owners/admins and
safe missing-ID probes for create/retry. Indexes include createdBy. All normal
Flutter History streams use orderByChild('createdBy').equalTo(currentUid), then
sort by original timestamp locally. Permission-denied listeners are recreated
after onboarding/verification grants access. Shared telemetry/readings stay shared.

Firestore accepts the corresponding human creates and owner metadata revisions;
reads/lists require ownership or admin privilege. Missing-document get is allowed
for a verified human so idempotent mirror creation can check an unused ID.
The mirror is deterministic and is not the authoritative History source.

## Local validation

```powershell
npm.cmd --prefix tools ci --no-audit --no-fund
firebase.cmd --config firebase.cloud-test.json emulators:exec --only database,firestore,storage --project demo-aquasense "npm.cmd --prefix tools test"
```

The isolated config uses ports 39840-39844. The existing firebase.rules-test.json
is preserved; its ports were occupied during a rerun. Java 24/Firebase CLI 15.34.2
emulators passed 83 tests; they emitted a rules-runtime NPE during shutdown after
the successful test exit. No test used the production project.

## Production commands: only after explicit approval

```powershell
firebase.cmd deploy --only database,firestore:rules --project fish-freshness-monitor
```

Do not use firebase deploy with no --only selector: that could deploy functions
or other resources outside this task. No paid Firebase functions are necessary.

For rollback, export live rules first, review the source rollback snapshots,
then deploy their reviewed equivalents. Retain owner-filtered private read
protections when rolling back write grants; do not blindly restore the old
shared-private-History reads. Keep all new records and objects.
Existing local/global History has no trustworthy owner marker; old v1 preference
keys are retained but are not automatically imported into any user's v2 History.
Recover them only after the owner can establish account ownership; do not guess.

Android now initializes with the existing public DefaultFirebaseOptions, as Web
does. If official google-services.json exists, the Google Services Gradle plugin
still processes it. An official file and correct OAuth/SHA registrations remain
necessary for native Google sign-in configuration; no OAuth IDs were fabricated.
