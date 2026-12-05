# Security verification report

Date: 2026-12-05 (Asia/Manila). Production rules, policies and accounts were not
mutated. The Git repository has no project baseline; no claim is made about
secrets in prior commits. Client-source/bundle scanning is recorded separately.

| Case | Evidence and actual status |
|---|---|
| Newly registered consumer | PASS default-claims unit logic; live registration/onboarding pending |
| Existing consumer, vendor, inspector, admin, super admin | PASS RTDB/Firestore role matrix in real local emulators |
| Unverified and anonymous | PASS emulator deny cases and client claim guard |
| pH device and camera device | PASS human-write rejection, mixed-claim rejection and hardware boundaries |
| Disabled account | PASS backend current-account eligibility logic; actual disabled-token staging test BLOCKED |
| Cross-user metadata access/modification | PASS owner queries, child reads, mirror reads and mutation negatives in emulators |
| Cross-user Supabase images | SQL/HTTP negative tests prepared; actual execution BLOCKED |
| Invalid image type and >10 MiB input | PASS client decode/signature/size tests; Storage HTTP enforcement pending staging |
| Invalid paths/checksums/storage metadata | PASS Firebase validation negatives; Supabase SQL/HTTP suite pending |
| Missing/invalid API config and privileged key rejection | PASS Dart and Node tests; real public configuration health returned HTTP 200 |
| Expired Firebase tokens | Fresh reload/forced refresh implemented; actual expired-token integration pending |
| Interrupted/ambiguous save | PASS injected network/permission/lost-response tests, stable IDs and retained bytes |
| Duplicate prevention | PASS outbox/ID tests and immutable emulator records; real storage retry pending |
| Browser refresh / app restart | PASS new-workspace reconstruction with identical UID/ID/bytes; actual live lifecycle pending |
| Android physical restart and second device | PENDING manual acceptance with deployed services |
| Image privacy/temporary access | Owner/admin RLS and short-lived URL code reviewed; live authorization pending |
| AI/hardware preservation | PASS existing regression suite with native decoder; no physical hardware test claimed |

## Executed verification

- flutter.bat pub get: PASS, existing pinned dependency constraints retained.
- Full flutter test with AQUASENSE_IMAGE_LIB_PATH configured: 275 PASS, 0 failures.
  Initial failures exposed a missing host native decoder, old legacy-model test
  paths/hash comparisons and a VM test importing browser-only types. The existing
  pinned native code was compiled; test fixtures were corrected using documented
  historical hashes. No model weights, mapping or qualification flags changed.
- Firebase RTDB/Firestore/legacy Storage emulator suite: 83 PASS, 0 failures.
  Earlier run: 73/74 until an old shared-History expectation was corrected.
  A rerun found occupied ports; isolated firebase.cloud-test.json passed. JVMs
  emitted an NPE during shutdown after the successful suite exit, then were cleaned up.
- Node configuration/provisioning security subset: 7 PASS, 0 failures.
- Chrome cloud-retry suite: 10 PASS, 0 failures with the reversible CanvasKit asset
  workaround described below. The initial broader command could not bootstrap
  and was terminated; it is not counted as a successful browser run.
- Supabase HTTP authorization suite: BLOCKED (exit 2), missing staging tokens and
  URL; no HTTP write requests sent. SQL policy execution: BLOCKED, no Docker daemon.
- Read-only production Supabase probe: auth health HTTP 200; anonymous private
  bucket lookup HTTP 400. This proves endpoint reachability only, not an
  authenticated upload, bucket setup, policy correctness or Firebase integration.

## Chrome runner workaround

Flutter 3.41.8's Windows browser test server returned 404 for its CanvasKit files,
although the files exist in the installed SDK. DevTools showed the resulting
WASM/module load failure before tests could run. No SDK or application file was
patched. The isolated browser's Fetch domain served those identical SDK bytes:

```powershell
flutter.bat test --no-pub --platform chrome test/cloud_inspection_retry_test.dart --verbose
# Take TEST_DEBUG_PORT from the DevTools listening URL in verbose output:
node tools/chrome-canvaskit-workaround.mjs TEST_DEBUG_PORT C:/src/flutter
```

The helper restricts itself to a localhost Flutter test tab and CanvasKit files,
reloads only that test iframe, and exits when the test browser closes. The
Flutter runner then reported 10 tests passed and exit 0. Test assertions are unchanged.

## Disabled-token acceptance blocker

Disabling Firebase Auth blocks reload/refresh and trusted current-account checks.
An already-issued JWT can remain cryptographically valid until expiration.
Supabase's third-party JWT verifier and claim-only database rules do not query
Firebase account state on every direct request. Immediate revocation therefore
needs a trusted revocation registry/bridge propagated to the relevant services,
or an approved server-gated write architecture. This task does not falsely claim
that a disabled custom claim or a client check solves that direct-token gap.
Actual disabled and expired token tests remain mandatory before production sign-off.

## Evidence

Local logs are under docs/cloud-integration/evidence/. They contain no intentional
credentials. The safe source/bundle scanner reports paths/counts only and scans
APK members without extracting them. Do not publish raw debug logs without review.

Final source/Web/APK scan: 229 files, zero privileged credential-pattern findings.
This pattern scan does not establish absence of every possible secret or inspect
unavailable Git history. The ARM64-targeted debug APK has no .env, heap-dump or
keystore members; its runtime ABI, decoder and model assets were inspected.
Web and ARM64 compilation passed; neither is proof of live login/upload behavior.
