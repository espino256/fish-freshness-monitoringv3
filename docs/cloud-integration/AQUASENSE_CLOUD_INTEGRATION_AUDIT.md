# AquaSense cloud integration audit

Audit date: 2026-12-05 (Asia/Manila). Source: this workspace, not earlier implementations.

## Investigation before implementation

Inspected app initialization, registration/session/verification, role provisioning,
camera capture/gallery/ESP32-CAM save, WorkspaceData/local History, Supabase upload
and read-back, RTDB streams/rules, Firestore mirror/coordinator/rules, Firebase
Storage legacy evidence rules, both launch scripts, admin tooling, tests,
Supabase migrations/configuration and pH firmware connection/diagnostic paths.

The directory is an untracked download inside a Git repository rooted at the
Windows user home. There is no project Git baseline or reliable project diff.
No commit, reset, clean or push is appropriate. Existing models, firmware,
calibration, UI and unrelated files must be preserved.

## Actual causes

* AppShell sets cloud write permission from inspector/admin only. Consumers and
  vendors are diverted into a local-only History entry, losing the full image.
* SupabaseStorageService explicitly rejects consumer/vendor app_role claims.
* RTDB and Firestore inspection/measurement creation also require inspector/admin.
* Default provisioning is attempted only when app_role is absent. Existing
  app_role accounts missing role=authenticated are never repaired. Provisioning
  errors are swallowed. Edge ensureDefaultRole does not reject disabled users;
  mixed device claims and legacy super-admin normalization need protection.
* The deployed-source SQL INSERT policy requires metadata.size/mimetype during
  authorization, when those fields may not exist. It also omits Firebase issuer
  and audience checks. Live policies cannot be inferred from this source file.
* LocalHistoryStore uses global keys across signed-in users, truncates at 200,
  and retains only thumbnails. Camera retry state exists only in memory.
* Cloud save uses a stable in-memory ID but no durable owner-scoped outbox. A
  restart can lose retry bytes. Failure cleanup can delete an object while an
  outstanding metadata request is still uncertain. Read-back does not fully
  compare retry payloads against existing metadata.
* Parent RTDB reads and Firestore reads expose all users' inspection metadata.
  Private images are owner-only, so shared History also gives broken previews.
* Firestore uses deterministic IDs and a retry queue already; preserve this
  architecture, but make pending mirror status visible and retain retries when
  primary data is confirmed.
* PowerShell launch supports run only; neither script strictly validates decoded
  legacy key role. Supabase configuration accepts arbitrary non-empty keys.
* .gitignore contains accidentally pasted PowerShell source.

## Preserved boundaries

Telemetry/readings remain hardware-only. Station administration and attribution
remain staff-restricted. Firebase remains the identity provider and RTDB the
primary store. No model mappings, thresholds, qualification flags, firmware,
GPIO, calibration, original cloud records or objects are changed.

## Limits of local evidence

Production policies, third-party-auth dashboard settings, deployed function
secrets, live accounts and physical hardware require owner/staging verification.
Firebase disabling/revocation does not immediately invalidate an already issued
ID token at offline JWT-verifying services. Client reload/forced refresh and
backend current-account checks reject disabled accounts on these app paths;
immediate revocation of direct stale-token access requires a trusted revocation
registry propagated to each service. Do not claim that emulator claims simulate
an actual Firebase-disabled account.

## Build/verification findings

Native Flutter tests initially lacked the already-required host JPEG decoder.
It was compiled from the existing pinned source. Historical model-fixture tests
had stale V8/legacy paths and comparisons; documented original hashes were used
to repair tests, without changing model source or qualification. A direct
browser-runtime import in a VM test was made conditional. The standalone docs
reference for another TFLite package is excluded from application analysis.

Android additionally lacked google-services.json. The app now uses its existing
public FirebaseOptions consistently; the Google Services plugin still applies
when an official native/OAuth file is provided. PowerShell --debug was consumed
as a common parameter, so the wrapper now exposes -DebugBuild explicitly.
An inherited 512 MiB Java heap caused excessive GC; a 2 GiB process-only override
was used for verification. Ninja then exposed a Windows 260-character path
limit; only the temporary FetchContent dependency name was shortened, preserving
archive/hash/compiler options. A transient CXX metadata file lock triggered
Flutter's automatic Gradle retry. No firmware or native numerical implementation
was changed.

Chrome test bootstrap received CanvasKit 404s from the installed Windows Flutter
test server. A reversible DevTools helper served the identical installed SDK
assets to the isolated test tab; the final Flutter runner passed 10 tests.

The Gradle retry then also found native metadata locked in flutter_litert's
shared Pub cache. The root build now scopes that plugin's CMake staging to
.cxx/flutter_litert inside this workspace and app staging to .cxx/app, rather
than changing cached dependency files or stopping unrelated user processes.
These generated directories are ignored by Git. No AGP/model/runtime versions
or native numerical compiler settings were changed.

File locks also recurred in Gradle's per-module intermediate logs despite
separate CMake staging. A final Android verification therefore uses an exact
client-source snapshot in a new temporary directory, without stopping the user
IDE/build. tools/create_android_build_snapshot.py verifies copied source hashes
and copies only the two validated public environment values. ANDROID_SNAPSHOT.json
records all 175 matching files and the source/snapshot paths. The APK result
from that isolated build is recorded in VERIFICATION_RESULTS.md: ARM64 passed;
universal failed on Windows native metadata locks. No snapshot source replaces
workspace files and no model/runtime versions are changed. The helper now excludes
generated local properties, crash dumps and logs from future snapshots.

An optimistic RTDB listener event is not accepted as server confirmation while
its inspection remains in the outbox. Unconfirmed entries stay visibly pending;
confirmed primary rows remain cloud records if mirror recovery is queued. Pending
records cannot be edited into conflict during recovery. Verified legacy staff
claims continue to authorize existing station/admin features while only the
Supabase save path waits for trusted role=authenticated claim repair.
