# AquaSense Step 49 AI integration report

Audit date: 30 November 2026 (Asia/Manila).

**Current outcome:** corrected preprocessing has passed on the physical Android
device using the exact 42,583-byte Colab image. The full prepared tensor hashes
match; the largest score difference from original Colab Keras/TFLite is
`2.384185791015625e-07`. Experimental Spoiled remains 96.80157%, official
Inconclusive. Independent freshness ground truth is unavailable. The separate,
unexecuted Gills V4 improvement notebook is prepared; training remains disabled.
See [Final root cause correction and V4 preparation](#final-root-cause-correction-and-v4-preparation)
for current evidence and task status. Earlier pending-Colab/parity statements
below describe earlier stages and are superseded by this final section.

## Initial architecture audit — completed before application changes

The initial working tree contained user changes in `docs/SENSOR_MANAGEMENT_REPORT.md`,
`firmware/esp32_ph_sensor/esp32_ph_sensor.ino`, its `secrets.example.h`,
`lib/services/sensor_monitor.dart`, `scripts/run-aquasense.ps1`, three camera/sensor
tests and `tools/rules.test.mjs`. `docs/ai_integration/` and `docs/migrations/`
were untracked. These are existing work, not Step 49 changes. No AGENTS.md was
found in this repository or the inspected ancestor directories.

| Area | Existing implementation and integration consequence |
| --- | --- |
| Architecture | Flutter `lib/screens`, `lib/models`, `lib/services`, `lib/widgets`; `WorkspaceData` aggregates sensor, cloud and local state. `CameraScreen` accepts an injectable inference service. |
| Inference | `AiInferenceService` serializes requests and disposal. The registry is `ExperimentalFishModel`, an enum of four older exports with pinned hashes. All class names currently return null. Gills V3 is absent from application assets/pubspec. |
| Native runtime | `ai_runtime_native.dart` verifies bytes, constructs an interpreter in an owned isolate, checks one FLOAT32 `[1,224,224,3]` input and `[1,3]` output, invokes and closes it in `finally`. Runtime construction occurs per invocation. Android device execution is separate from a successful APK build. |
| Web runtime | A separate conditional import uses `flutter_litert` LiteRT.js/WASM, with timeout/late-completion cleanup. It specializes dynamic batch metadata in an in-memory copy for old exports. This is not evidence that the new Gills V3 export works in a browser. Failures return runtime-unavailable results. |
| Camera/gallery | `image_picker` supports camera/gallery, cancellation and file-size checks. `_busy` gates UI requests; `_analysisRevision` rejects late analysis/preview results. EXIF and user rotation are baked for preview/preparation. |
| ESP32-CAM | Existing camera service abstraction supports secured and standard modes, stream generation guards, snapshots, fallback, timeouts and disconnect cleanup. Capture then enters the same inspection flow. Hardware/LAN acceptance remains separate. |
| Fish part | Gills, Eyes and Skin/Scales have explicit manual controls. A settings preference can select the older fine-tuned scales export. Both scales routes and Eyes need screening gates for Step 49. |
| Preprocessing | `VisualInspectionService` permits still JPEG/PNG, at most 10 MiB and 16 megapixels, and checks dimensions before pixel decode. It bakes orientation/rotation and produces RGB float32, half-pixel bilinear 224x224, raw 0–255 values. The graph is expected to normalize. ROI calculates image descriptors separately; it does not crop the model input. The UI currently implies ROI focuses the AI, which needs correction. |
| Image quality | Darkness, exposure and variance checks are input-quality checks, not fish identification, freshness classification, or a substitute AI model. Non-fish/wrong-part rejection is not validated. |
| Interpretation | `interpretExperimentalPrediction` currently permits named results once `classMappingVerified` is true, using user class-map/threshold preferences. That is insufficient for Step 49: provenance verification must not enable official classification. Gills must use its fixed mapping and 0.85 experimental gate, and keep its official outcome Inconclusive. |
| Result UI | Camera shows preview, part, result, score, explanation, pH and timestamp. Model identity/validation details and a distinct experimental label are needed. Saving currently requires completed inference, so screened-out and unsupported-platform Inconclusive inspections cannot be saved. |
| Sensor management | Reviewed the latest `docs/SENSOR_MANAGEMENT_REPORT.md`, including the continuation, provenance restrictions, local results, physical procedure and deployment gates. `SensorMonitor`/`WorkspaceData.savePh` reject ineligible live captures and isolate diagnostics. Do not change this architecture, calibration, firmware or historic measurements. |
| pH association | Camera's optional live association reads `WorkspaceData.latest` after a same-sample confirmation and can follow a later value without a recorded measurement ID. The history option filters by session, but `InspectionDraft` has no measurement-ID field. Replace this link with an explicitly selected actual recorded fish measurement and retain its ID/time separately. Never promote a water/buffer diagnostic or present an old reading as current. |
| Firebase RTDB | Existing paths: `/telemetry`, `/readings`, `/measurement_history`, `/visual_inspections`, `/analyses`. CloudHistoryService uses an inspection ID, existing-record checks, private-image readback and image cleanup/recovery. Auth/rules restrict writes to verified inspector/admin accounts. Do not overwrite historic records. |
| Schema | RTDB and Firestore validate field allowlists. Current schemas support classification, confidence, model filename, mapping flag, timestamps and a measurement ID, but not a complete dedicated experimental prediction/checksum/version/official-status object. New fields require a reviewed schema/mirror migration before use; deployment needs explicit approval. |
| Supabase | `SupabaseStorageService` preserves the private `fish-inspections` bucket, Firebase token callback, fresh inspector claims, UID/part/inspection image paths, checksum/readback, signed URLs and guarded deletion. No service-role key belongs in the app. No live storage write is needed for the audit. |
| History/analytics | Cloud/local records become `InspectionEntry`; History supports search, part/result/date filters, details, edit/audit, CSV and image previews. Dashboard/reporting distinguish Inconclusive from official categories. New experimental fields must round-trip without becoming official result counts. |
| Existing tests | Dart unit/widget suites cover inference/shape/output checks, preprocessing, ROI, camera, auth, upload, history, reporting, pH and sensor management. Integration tests execute older models and optionally use external references; their hardcoded old-export scores must not be reused for Gills V3. Node tests use isolated Firebase demo emulators. |

## Model integrity — integration gate

All eight requested input files exist. All six artifacts listed in the supplied
`file_hashes.json` match their expected SHA-256 values. The Gills model is
9,563,456 bytes and matches the separately supplied expected hash:

`dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e`.

The package does **not** supply an expected checksum for
`integration_config.json`. Its measured SHA-256 is
`929258f0b7fe9230e8eb5d01f4e0a7868a03776f5c409c8b0338472c471a52ad`.
This is a computed identity, not verification against an independently supplied
expected value. The hash inventory itself has measured SHA-256
`22c6a1f6e637a39de430aa638c8c09ce50d55c8914e4b87cefb8dbd39bc6fdfe`;
an inventory conventionally cannot contain its own hash.

**PASSED after explicit user authorization:** The user stated: "I explicitly
authorize the use of the current integration_config.json only after validating
its contents against the verified model manifest, final screening report, and
model readiness report." (Line wrapping added; no change in meaning.)

The user explained that the original Colab script generated this file separately,
authorized a computed local baseline after content verification, and required
integration to stop on any inconsistency. The configuration was compared against
all six verified artifacts, including evidence links, class indices, Gills V3
version/filename/0.85 threshold, Eyes V4 and Skin/Scales V3 screening failures,
all official-disabled flags, independent-validation state and manifest/parity
preprocessing. All 46 package/contract checks pass. No inconsistency was detected.

`LOCAL_CONFIG_INTEGRITY_BASELINE.json` records this decision and source hashes.
The computed config SHA-256 is a **locally verified baseline**, not an independently
supplied original checksum. Neither the config nor the supplied hash inventory
was changed. `tools/verify_ai_package.py` fails closed on missing/corrupt artifacts,
config baseline drift or policy disagreement. Six negative/positive verifier tests
pass; malformed fixtures are temporary software tests, never original evidence.

## Manifest and preprocessing contract

Verified manifest identity: `aquasense_gills_v3`, version
`3.0.0-experimental`, MobileNetV2. Manifest and parity report agree on:

- FLOAT32 input `[1,224,224,3]`, RGB, 0–255 values, bilinear resizing.
- Embedded normalization `x / 127.5 - 1`; no external normalization.
- FLOAT32 softmax output `[1,3]`; 0 Fresh, 1 Moderate, 2 Spoiled.
- Experimental acceptance uses maximum score **>= 0.85**; invalid outputs and
  lower scores abstain. Softmax scores are uncalibrated.
- Gills experimental inference permitted; independent specimen validation,
  official classification and food-safety certification remain false.
- Eyes V4 and Skin/Scales V3 failed screening and must not run active inference.

The supplied manifest/parity summaries do not specify the original decoder,
EXIF policy, bilinear coordinate convention, alpha handling or JPEG decode
rounding. The current Flutter implementation's behavior can be documented and
unit-tested, but exact equivalence to training cannot be asserted from these
summaries. No verified reference images, per-image predictions or training
preprocessing source are supplied. Their hashes are referenced in reports;
referenced-but-unsupplied evidence is not treated as a missing *required*
package file.

## Root causes and required implementation work

1. The app selects legacy exports, not the supplied Gills V3 model.
2. Its enum lacks the manifest contract, readiness/platform state and fixed
   experimental threshold. A filename alone cannot prove tensor compatibility.
3. Class provenance and independent validation are separate gates; the current
   interpretation function conflates them if its flag is enabled.
4. Eyes/scales currently have runtime routes despite the new screening policy.
5. Experimental prediction metadata and recorded-measurement linkage do not
   fully survive the current save/local/mirror/history schemas.
6. The Camera UI and save rules need distinct experimental, Inconclusive and
   official-disabled states, including unsupported-platform results.

## Implementation changes and modified files

Implementation completed with the following safeguards:

- Added exact-byte copies of Gills V3 and its pinned manifest to `assets/models/`
  and declared just those two assets in pubspec. All prior model files remain.
- Expanded `ExperimentalFishModel` with version, anatomy, shape, preprocessing,
  threshold, availability, validation/official status and platform capability.
  `GillsModelManifest` validates the pinned manifest bytes and rejects contract
  disagreement. Runtime loading independently verifies the actual model bytes.
- Retained native isolate ownership and interpreter tensor checks. The graph
  reader and actual native interpreter both confirm FLOAT32 `[1,224,224,3]` to
  FLOAT32 `[1,3]`. Graph MUL `0.007843137718737125` then ADD `-1` confirms embedded
  normalization. No weights or graph operations were edited.
- Kept the existing raw RGB preprocessing. Added checks for manifest drift and
  no double normalization; preserved decode limits, EXIF/user rotation, RGB order
  and fractional half-pixel bilinear resizing. Exact training decoder equivalence
  remains pending original fixtures.
- Gills emits named **experimental** predictions only for valid probability
  distributions with verified mapping and maximum score >= 0.85. The official
  result always remains Inconclusive; user mapping/cutoff preferences cannot
  override this. Invalid output scores are discarded, including NaN/Infinity.
- Both ordinary/fine-tuned Scales paths and Eyes stop before interpreter loading.
  The browser runtime returns an explanatory Inconclusive/unavailable result,
  with no fake scores, heuristics or native FFI import.
- Duplicate in-flight requests using the same request identity are coalesced;
  UI busy/save guards and revision checks prevent duplicate operations and late
  results. Tests cover clear during inference, switching parts, navigation and
  compact/tablet/desktop completed-result layouts. Thumbnail creation is injectable
  in widget tests; production continues using `ThumbnailService.create`.
- Camera displays model version, status, experimental prediction, uncalibrated
  model score, validation state and official Inconclusive result separately.
  Unsupported/screened-out/failed analyses can be saved after valid image checks.
  Unavailable pH/timestamps show N/A. Rotated inspections save the oriented image
  and a matching thumbnail. ROI wording now correctly states that descriptors
  use the ROI while inference uses the full image.
- Removed the Camera-only unrecorded-live pH association. Users explicitly select
  an actual same-session record from measurement history; its ID/time are retained.
  Sources outside the recorded Manual Entry / ESP32 DevKit V1 contract (including
  water/buffer diagnostics), invalid/future values and vanished records are rejected.
  Historical pH is labeled as recorded, never current. Cloud saving re-reads and
  compares owner, session, source, value and timestamp before uploading an image;
  local-only measurements must be recorded in cloud history before cloud linkage.
- Official categories/confidence and arbitrary unrecorded pH are rejected at the
  new save boundary. Local saves retain a stable ID and experimental evidence;
  retries do not create another local row. New experimental evidence forces
  Inconclusive when cloud/local rows become history entries, even if a category
  field from another client claims Fresh.
- Existing database field allowlists are preserved. A versioned
  `AQUASENSE_AI_V1` envelope in the existing <=1000-character notes field carries
  experimental prediction/score/version/checksum, official-disabled and validation
  flags, reason, and optional measurement timestamp. Existing ID/createdBy/part/
  imageStorage/measurementId/ph/timestamp fields retain their existing contracts.
  History decodes the envelope for human-readable details and separate CSV columns.
  Human-note edits preserve the envelope, including an emptied note; changing
  fish/measurement linkage of a new pH-linked record is rejected so immutable pH
  cannot be relabeled as another measurement. The envelope reduces the remaining
  space available for human notes; overlength input is rejected explicitly.
- Fixed an existing Firestore mirror bug: string `sessionId` had been included in
  the numeric-field loop and silently dropped. It now passes through the existing
  allowed string field. Experimental evidence mirrors through the existing notes
  field; no new database rules or production migrations are needed for this format.
- Settings explains the locked 85% Gills policy and disabled Eyes/scales routes.
  Sensor management source, calibration, firmware, database rules, Supabase private
  storage service/SQL and all original supplied evidence were left untouched.

Changed application files: `pubspec.yaml`; two new Gills assets;
`lib/models/{experimental_ai,inspection_entry,inspection_ai_evidence}.dart`;
`lib/services/ai/{ai_runtime,ai_runtime_web,model_registry}.dart`;
`lib/services/{ai_inference_service,cloud_history_service,firebase_service,
firestore_sync_service,freshness_interpreter,visual_inspection_service,
workspace_data}.dart`; `lib/screens/{camera_screen,history_screen,settings_screen}.dart`;
`lib/widgets/experimental_inspection_details.dart`.

Verification changes: new `test/gills_v3_contract_test.dart`,
`test/gills_v3_native_test.dart`, `test/support/browser_test_assets.dart`;
updated inference, interpreter, image-region, batch-one, details, workspace and
camera-capture tests; `integration_test/support/ai_platform_checks.dart`;
`tools/{verify_ai_package.py,test_verify_ai_package.py,gills_synthetic_reference.py,
ai-integration-rules.test.mjs,package.json}`. Legacy batch-one regression tests
still inspect the preserved old files directly without enabling their runtime
routes. Original optional real-image integration parity remains available; it is
not claimed as executed without exported fixtures.

New documentation/evidence: this report, `LOCAL_CONFIG_INTEGRITY_BASELINE.json`
and `fixtures/gills_v3_synthetic_reference.json`. The original integration package
is rechecked after changes.

## Verification and inference parity

Actual local results and logs are recorded below. No physical-device testing
or independent freshness validation was performed in this task.

The native Flutter test ran the real new model using the installed LiteRT 2.21.0
C API library. A separate Python/ctypes path generated a synthetic RGB tensor
reference. The Flutter-prepared tensor SHA-256 is
`7a6d89d6636b1f93c8a19e19f9fbe97709ac912c824d304462c9d84984cd8344`.
Both paths returned `[0.00013774956460110843, 0.000006686709639325272,
0.9998555183410645]`, maximum absolute difference **0.0**, tolerance **0.0001**.
This is a local synthetic software agreement check using the same runtime library,
not an independent fish-image reference or freshness-accuracy result. The fixture
labels this explicitly. See `build/ai-integration/gills-v3-flutter-synthetic-comparison.json`.

Android: native inference code is implemented and APK builds locally. Actual
Android installation, ABI/device/runtime execution and camera permissions remain
PENDING. Desktop CPU execution does not establish Android device acceptance.
The final read-only `adb devices -l` check detected **0 Android devices**; no
installation or hardware operation was attempted.

Web: conditional compilation/build and an explicit Inconclusive fallback are
implemented. Browser inference is intentionally unsupported for this export in
this release; the previous legacy-export JS route was not reused as evidence of
V3 compatibility. Browser software regression results are recorded below.

Firebase: 50 tests pass against isolated demo RTDB/Firestore/Storage emulators,
including two new V3 persistence/authorization cases. Rules were copied unchanged
into the ignored local emulator directory. Verified workspace members intentionally
share inspection metadata under the existing rules; owner-only changes, anonymous/
device denial and owner-bound image storage remain separate contracts. No production
rules, records or migrations were deployed.

Supabase: source and existing SQL policy audit confirms the private bucket,
Firebase inspector-token checks, deterministic UID/part/ID path, no-upsert upload,
checksum/readback, duplicate recovery and signed-URL handling remain intact.
The real Supabase service was not written to or migrated. Live authenticated
upload/readback/ownership acceptance is **PENDING**; Firebase Storage emulator
tests do not establish Supabase RLS or network execution.

The supplied upstream Keras-to-TFLite report records 105/105 class and threshold
matches, maximum absolute difference `7.62939453125e-06`, tolerance `0.0001`.
That is supplied upstream evidence, **not Flutter inference parity measured here**.
Flutter V3 parity remains PENDING because the referenced predictions/images are
not in this package.

## Physical device acceptance checklist — PENDING

After integrity and implementation gates pass:

1. Install the verified debug APK on a supported real Android device; record
   Android/ABI, runtime, exact model hash and actual tensor metadata.
2. Compare known hash-verified reference images and expected tensor/scores using
   the supplied upstream tolerance. Record maximum differences and threshold
   decisions; do not label synthetic fixtures as real fish validation.
3. Exercise phone camera, gallery and physical ESP32-CAM snapshot, permissions,
   cancellation, corrupt/oversized inputs, image/part changes, repeated taps,
   navigation and interpreter disposal.
4. Check Gills threshold boundaries, disabled Eyes/scales, clear Inconclusive
   reasons, experimental labels and official classification disabled on compact
   phones/tablets and browsers. Record browser inference support independently.
5. Link only an actual recorded same-session fish measurement, preserve its ID
   and original timestamp, and verify diagnostic/stale-live rejection. Never
   activate FISH/LIVE or recalibrate as part of visual integration.
6. Use an authorized test account/environment for private-image upload/readback,
   duplicate retry, sign-out/access denial, metadata persistence, mirror status,
   History, CSV and unchanged pH charts. Production writes/deployments need
   separately applicable authorization.
7. Keep independent freshness validation and any future combined visual/pH
   method pending a scientific validation protocol. Experimental Fresh is not
   proof of safety to consume.

## Future Eyes V5 and Skin/Scales V4 work — PENDING

Review label/reference quality and actual specimen identities first. Separate
specimens across train/validation/test partitions, complete manual part/ROI
review, and improve underrepresented classes and capture diversity. Define
screening criteria and threshold selection using validation data before opening
reserved tests. Assess critical Spoiled-as-Fresh errors and class coverage,
independent specimen performance, confidence calibration, wrong-part/non-fish
inputs and export/runtime parity. Preserve V4/V3 checkpoints and reserved tests.
Training or validation accuracy alone cannot enable deployment or official
freshness classification.

## Completion status

| Workstream | Status | Limit |
| --- | --- | --- |
| Initial architecture audit | PASSED | Source inspection completed before application edits. |
| Six checksummed package artifacts | PASSED | All expected hashes match. |
| Complete package integrity gate | PASSED | Explicit authorization, semantic verification and local config baseline recorded; 46 checks pass. |
| Gills registry/runtime/UI/persistence integration | PASSED | Experimental only, verified manifest/bytes and fixed threshold; official result Inconclusive. |
| Local software verification | PASSED | Analyzer clean; 218 Flutter, 70 Chrome, 6 Python and 50 emulator tests pass; Web/debug APK builds pass. |
| Flutter V3 reference parity | PENDING | Verified reference image/prediction fixtures unavailable. |
| Real Android/ESP32-CAM acceptance | PENDING | Physical testing required. |
| Independent freshness validation | PENDING | No independent freshness claim permitted. |
| Production migrations/rules deployment/firmware upload | PENDING | Explicit approval required; not performed. |

## Actual command outputs and artifact paths

Commands ran from the repository root unless otherwise stated. Final exit codes
were 0 for each successful command below. Flutter SDK/package caches required
normal local access outside the workspace; no automatic approval rejection
prevented the final verification. Existing Supabase **client** defines were read
in memory for builds, without changing `.env` or dependency versions. Final
build commands set process-local `DEBUG` empty to avoid batch command echo, and
APK compilation used process-local `_JAVA_OPTIONS=-Xmx2g`. No repository Gradle
configuration was changed. `pubspec.lock` has no content diff.

```text
python tools/verify_ai_package.py
PASSED 46 package checks
Log: build/ai-integration/package-final.json

python -m unittest discover -s tools -p test_verify_ai_package.py -v
Ran 6 tests in 1.414s
OK
Log: build/ai-integration/package-tests.log

flutter pub get
Got dependencies!
63 packages have newer versions incompatible with dependency constraints.
Log: build/ai-integration/pub-get-authorized.log

flutter analyze --no-pub
No issues found! (ran in 40.2s)
Log: build/ai-integration/analyze-passed.log

flutter test --no-pub --reporter expanded
00:54 +218: All tests passed!
Log: build/ai-integration/flutter-test-verified.log

flutter test --no-pub --platform chrome --reporter expanded test/gills_v3_contract_test.dart test/ai_inference_service_test.dart test/experimental_inspection_details_test.dart test/esp32_camera_capture_flow_test.dart test/esp32_camera_stream_flow_test.dart test/sensor_monitor_test.dart test/ph_recording_test.dart test/sensor_management_panel_test.dart
02:28 +70: All tests passed!
Log: build/ai-integration/chrome-verified.log

# From tools; isolated localhost demo project, unchanged copied rule files:
firebase.cmd --config ../build/ai-integration/firebase.json emulators:exec --only database,firestore,storage --project demo-aquasense "npm.cmd test"
# tests 50
# pass 50
# fail 0
# skipped 0
Script exited successfully (code 0)
Log: build/ai-integration/emulators-complete.log

flutter build web --no-pub [existing local client defines supplied]
Compiling lib\main.dart for the Web...                            172.9s
Built build\web
Log: build/ai-integration/web-final.log

flutter build apk --debug --no-pub [existing local client defines supplied]
Running Gradle task 'assembleDebug'...                             74.6s
Built build\app\outputs\flutter-apk\app-debug.apk
Log: build/ai-integration/apk-final.log

# Actual native runtime, synthetic software reference only:
flutter test --no-pub --reporter expanded test/gills_v3_native_test.dart
maximumAbsoluteDifference: 0.0
absoluteTolerance: 0.0001
00:01 +1: All tests passed!
Log: build/ai-integration/native-test.log

git diff --check
[exit 0; no whitespace errors]

# Preserved legacy export checks, after correcting the test display name:
flutter test --no-pub --reporter expanded test/batch_one_model_test.dart
00:04 +5: All tests passed!
Log: build/ai-integration/legacy-model-regression.log
```

The real native test used the already installed Windows library through the
plugin's supported process-local `TFLITE_LIB_PATH` test override, pointing to
`build/windows/x64/runner/Debug/libtensorflowlite_c-win.dll`. The synthetic fixture
was generated with `python tools/gills_synthetic_reference.py --library
build/windows/x64/runner/Debug/libtensorflowlite_c-win.dll --output
docs/ai_integration/fixtures/gills_v3_synthetic_reference.json`. It records model,
input and runtime-library hashes and never replaces upstream reports.

The Chrome suite needed the existing Windows CanvasKit test-server workaround.
The browser unit-test binding additionally had no native `flutter/assets`
responder: initial real-asset checks timed out without making an HTTP request.
`test/support/browser_test_assets.dart` now supplies a **test-only** asset message
adapter that fetches actual bundled bytes. The isolated runner received unchanged
local files from `build/web/{canvaskit,assets}` using
`build/ai-integration/serve-test-assets.cjs <isolated-debug-port>`; this affects
neither production loading nor assertions. Evidence is in
`build/ai-integration/browser-assets-verified.log`. The browser checksum and
manifest-corruption tests passed against actual bytes, not replacement models.

Earlier unsuccessful runs remain in `build/ai-integration/`: analyzer lint
findings were corrected; the camera test needed a rendered frame, an injected
test thumbnail and explicit auto-save=false to isolate lifecycle assertions from
unmocked platform storage. The initial emulator config referenced rules outside
its CLI project directory; final runs use byte-identical copies inside the local
config directory and unused loopback ports 44771–44776. A new authorization test
initially assumed private metadata reads; it was corrected to the documented
shared-workspace contract and now also verifies anonymous/device read denial and
non-owner write denial. No existing tests were removed or silently skipped to
obtain the successful results. An unsupported Chrome command-line flag was
removed from a failed invocation; the final command above uses supported options.

Web builds emitted Wasm dry-run advisories and font-tree-shaking messages. The
emulators emitted Node/Java deprecation and Storage shutdown warnings after the
50 passing tests; the final process exit was 0. Initial sandbox-limited Flutter
wrappers were stopped, then the requested commands ran with SDK/cache access.
No failing application checks remain; original-image parity and physical service
acceptance are separate pending requirements.

| Built artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| `build/app/outputs/flutter-apk/app-debug.apk` | 267618755 | `a54ecb63d6e716b822140d0c4748f8b8723bf7c284dca930d573df8b60b88107` |
| `build/web/main.dart.js` | 4078679 | `01f4144022082a7f70371b960d3f002c32b4e6fd389b9839a7a5a0d981d4b654` |

The model was checked again inside **both** built outputs: the Web asset and APK
ZIP entry `assets/flutter_assets/assets/models/aquasense_gills_v3_model.tflite`
match `dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e`.
See `build/ai-integration/built-artifact-verification.json` and
`build/ai-integration/supplied-artifact-integrity.json`. Database emulator rule
copy and source both hash to
`0116691736deb2d93af1a0db7c583e7819e172b2c9d9fbee3bff650f400d8f4a`.

## Required test coverage and remaining limits

| # | Requirement | Status | Actual evidence / limitation |
| --- | --- | --- | --- |
| 1 | Model asset availability | PASSED | Real bundled Gills asset/manifest and both built outputs checked. |
| 2 | SHA-256 integrity | PASSED | 46 package checks, actual asset checks, corrupted model/manifest rejection. |
| 3 | Manifest parsing | PASSED | Actual manifest plus incompatible policy/version/normalization mutations. |
| 4 | Input/output tensors | PASSED | Actual native interpreter contract; shape/type negative tests; graph inspection. |
| 5 | Class mapping | PASSED | Exact provenance map; reordered outputs/policy mutations rejected. |
| 6 | Image preprocessing | PASSED / PENDING | RGB range, no double normalization, bilinear fractions, EXIF/rotation/ROI software checks pass; original training decoder/image parity pending fixtures. |
| 7 | Experimental Gills inference | PASSED / PENDING | Real desktop CPU execution passes; Android physical execution pending. |
| 8 | 0.85 threshold boundaries | PASSED | At/above accepts experimentally, immediately below abstains, all official results Inconclusive. |
| 9 | Eyes fallback | PASSED | No interpreter loaded; screening explanation and empty scores. |
| 10 | Skin/Scales fallback | PASSED | Both preserved scales routes disabled, including explicit fine-tuned preference. |
| 11 | Invalid/oversized images | PASSED | Existing corrupt, unsupported, size, dimension, light/detail and still-image tests retained. |
| 12 | Unsupported platform | PASSED | Browser fallback has explanation and no fabricated output; Chrome suite passes. |
| 13 | Stale result prevention | PASSED | Clear while inference pending rejects its eventual result. |
| 14 | Fish-part switching | PASSED | Previous prediction clears; new part status displayed. |
| 15 | Duplicate requests | PASSED | Identical in-flight inference coalesced; busy/save guards and stable local ID retries. |
| 16 | Firebase authorization | PASSED | 50 isolated emulator tests, including new V3 schema and access cases. |
| 17 | Supabase private image storage | PENDING | Existing storage/auth/SQL audited and unchanged; metadata compatibility tested; authenticated network upload/readback/RLS acceptance requires a test environment/account. |
| 18 | Recorded pH association | PASSED | Session/source/value/time guards, membership in recorded history, retained ID/time; cloud re-read verification implemented. Live cloud end-to-end acceptance remains pending. |
| 19 | Diagnostic isolation | PASSED | Diagnostic sources rejected by association; sensor/ph and emulator regression suites remain passing. |
| 20 | History persistence | PASSED | Cloud-format parsing, local save/reload, stable-ID retry, separate CSV fields and mirror schema tests. |
| 21 | Responsive UI | PASSED | Completed result at 320/768/1280 px, details with enlarged text, existing phone/tablet/desktop/dark-theme suites. |
| 22 | Official safeguards | PASSED | Registry always disabled, interpreter never promotes official result, save boundary rejects official categories/confidence, experimental history entries remain Inconclusive. |

The integration is implemented and locally verified within the limits above.
Physical-device execution, real Supabase acceptance, original-image inference
parity, independent specimen/freshness validation and production rollout remain
explicitly pending. The project is not declared independently validated or fully
ready for official freshness classification.

## Physical acceptance continuation — 30 November 2026 (Asia/Manila)

This continuation preserves the completed Step 49 implementation and its results
above. Application source, model weights, calibration, production rules and
existing records have not been rewritten for acceptance testing.

### Task 1 — Android installation and startup: PASSED, log visibility limited

- ADB: `C:\Users\JohnL_HCK\AppData\Local\Android\Sdk\platform-tools\adb.exe`.
  Initial `adb devices -l` returned no devices. After the user connected and
  authorized USB debugging, it reported `f4319ad2 device`, model `vivo_1906`.
- Physical device: vivo 1906, Android 11 / API 30, ABI list
  `arm64-v8a,armeabi-v7a,armeabi`; physical display 720x1544 pixels (`adb shell wm size`).
- `aapt dump badging` confirms `com.example.aqua_sense`, versionName `1.1.0`,
  versionCode `2`, minSdk 24, targetSdk 36, launch activity
  `com.example.aqua_sense.MainActivity`, native ABIs arm64-v8a/armeabi-v7a/x86_64.
  INTERNET and CAMERA are declared; declaration does not prove a runtime camera
  permission has been granted.
- The main APK remains `build/app/outputs/flutter-apk/app-debug.apk`, 267618755
  bytes, SHA-256 `a54ecb63d6e716b822140d0c4748f8b8723bf7c284dca930d573df8b60b88107`.
  `apksigner verify --verbose --print-certs` exited 0: `Verifies`, v2 true,
  Android Debug certificate SHA-256
  `45d61484197ec04618f0724ed289488dfa844206476daa2c6cbfd3d2bf393b74`.
- No matching installed package was found before installation, so this was a
  first installation under this package ID. No other application was removed.
  `adb -s f4319ad2 install -r .../app-debug.apk` returned
  `Performing Streamed Install` / `Success`. No uninstall, package-data clear,
  downgrade flag, firmware upload or database migration was run.
- `am start -W` initially returned `Status: timeout`, `WaitTime: 11638`.
  Subsequent UI inspection and screenshot confirmed the working login screen,
  and the user then signed in directly and reported the Dashboard open. The
  authenticated Settings camera-test dialog was subsequently visible.
- App-only logcat capture succeeded but exposed only a few native lines, including
  a MediaTek property-access warning and a native connection trace. No fatal or
  unhandled Dart exception was present in this limited capture. No detailed
  Firebase/Supabase initialization or TFLite trace was available; absence of such
  markers is not treated as a successful interpreter/storage test. The user’s
  completed sign-in and authenticated UI are recorded separately from log evidence.

Evidence: `build/physical-acceptance/{adb-devices.log,apk-badging.log,
apk-signature.log,adb-install.log,android-launch.log,installed-package-before.log,
installed-package-after.log,android-login.png}`. Raw logcat/UI dumps with
`private` in their filenames remain local and should not be published as-is.

### Tasks 2, 4 and 6 — physical image, storage and pH acceptance: PENDING

The verified APK is running on the real phone. Actual camera/gallery selection,
Gills interpreter output, permission prompts, Eyes/scales fallback, save/readback,
History image preview and a legitimate recorded fish pH link still need execution
with an available real image/measurement and the signed-in account. No image,
prediction, pH value, inspection ID or storage success has been invented. No
diagnostic water/buffer snapshot will be substituted for a fish measurement.

For the next phone steps, review the current auto-save preference before selecting
test images; use explicit saving for the single agreed physical inspection. Keep
the pH choice at No pH unless an actual same-session recorded fish measurement is
available. A missing measurement must remain N/A. Inspect save stages separately:
fresh Firebase identity/role checks, Supabase upload, readback/hash confirmation,
Firebase metadata, mirror status, and History preview. Retrying the same inspection
must retain its ID/path; do not create another inspection simply to test retries.

### Task 5 — ESP32-CAM: BLOCKED by current network reachability

The user identified an ESP32-CAM on a USB programmer base and supplied the known
IP `192.168.1.11`. The checked-in active sketch is
`firmware/esp32_cam/esp32_cam.ino`, not `reference/CameraWebServer.ino`.
Its source specifies Serial 115200, `/capture` on port 80 (also 81), `/stream` on
80, and `/control` on 81, with existing Basic authentication. The source alone
does not establish which firmware is installed on the physical board.

Actual initial camera probes:

```text
http://192.168.1.11/capture     timed out after 8254 ms
http://192.168.1.11:81/capture  timed out after 8002 ms
Android Wi-Fi TCP port 80: nc: connect: No route to host
Android Wi-Fi route: 192.168.1.0/24 dev wlan0 ... src 192.168.1.3
Computer Wi-Fi IPv4: 192.168.1.4; gateway: 192.168.1.1
Actual JPEG images retrieved: 0
```

The matching subnet is not proof of a powered/reachable camera or the same Wi-Fi
SSID. A changed DHCP address, power problem, disconnected camera or isolation
remains possible. No authentication policy was weakened and no firmware/settings
were changed to make the probe pass. Evidence:
`build/physical-acceptance/{esp32cam-http-preflight.json,
android-camera-network.json,android-network-route.log}`.

Physical setup sequence for the existing USB base:

1. Connect its existing assembled USB base using a known working USB data cable.
   Keep the normal wiring and saved Wi-Fi credentials. Do not press Upload or
   change board partitions, flash settings, calibration or firmware.
2. In Arduino IDE, identify the camera’s actual port under Tools → Port. Do not
   select the pH board’s port. Open Serial Monitor at 115200, then briefly press
   the **camera** RST button to obtain a fresh startup message.
3. Record the actual ready/IP line. For this active sketch it should resemble
   `Camera stream http://<actual-IP>/stream (controls on port 81)`. A different
   message may identify a different installed sketch; do not infer its ports
   solely from the reference filename or an old remembered address.
4. Check the phone’s Wi-Fi network against the network already configured for
   the camera, using the existing setup/router information. Do not change the
   firmware credentials as a troubleshooting shortcut.
5. Once the actual IP/firmware behavior is established, use the corresponding
   AquaSense camera mode and addresses. For the active secured sketch: stream
   `http://<actual-IP>/stream`, control `http://<actual-IP>:81`, capture
   `http://<actual-IP>/capture`. Enter the existing camera password only in
   AquaSense. A 401 response proves an authentication requirement, not failure
   of the image decoder. A connection timeout proves neither successful auth
   nor a working camera.
6. Test a real JPEG retrieval and preview, then select Gills and capture the
   agreed actual subject. Confirm experimental labeling and official Inconclusive.
   Save one authorized actual inspection, verify readback/metadata/History, then
   test cancellation and timeout with no duplicate record or stale result.

### Task 3 — reproducible original-image parity workflow: PREPARED; execution PENDING

No original fish-image files, canonical original preprocessing tensors, or
per-image Gills V3 TFLite reference scores were found locally. The previous
synthetic reference is retained as synthetic evidence only. The older
`tools/export_ai_reference.py` exports Keras scores with an assumed loader; it
does not establish this task’s original Gills V3 TFLite preprocessing provenance.

Required inputs from the original Colab environment:

1. Original `aquasense_gills_v3_model.tflite` matching
   `dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e`.
2. Unchanged original fish JPEG/PNG files used for reference comparison, with no
   gallery export, screenshot, crop, recompression or orientation rewrite.
3. The actual original decoding/resize/orientation code from the training/export
   notebook. Provide it as `original_preprocessing.py`, exporting
   `prepare_original(encoded_bytes)`. It must return `{'tensor': <original numpy
   float32 [1,224,224,3]>, 'orientation': {...}}`, with orientation fields
   `policy`, `decoded_width`, `decoded_height`, `oriented_width`, `oriented_height`.
   The policy and dimensions must describe actual processing, not inferred values.
   RGB must remain 0–255 because normalization is embedded. Do not silently add
   EXIF handling, rescale twice, or substitute an Eyes preprocessing function.
4. `provenance.json`, identifying the original notebook/dataset context and
   `source_kind: "original_fish_images"`, `original_preprocessing_confirmed: true`,
   plus `preprocessing_description`. That confirmation is the owner’s provenance
   statement, not an independent machine verification of fish identity/freshness.

Copy `tools/export_gills_original_reference.py` into Colab as
`/content/export_gills_original_reference.py`. The script performs no training,
conversion or model modification and rejects existing output directories. In
the original environment, run this cell after filling the actual source paths:

```python
from pathlib import Path
import json, subprocess, sys, shutil

MODEL = Path('/content/gdrive/MyDrive/AquaSense_Gills_V3_Training/aquasense_gills_v3_model.tflite')
IMAGES = []  # Fill with the actual unchanged original fish-image Paths.
PREPROCESSOR = Path('/content/original_preprocessing.py')
PROVENANCE = Path('/content/provenance.json')
OUTPUT = Path('/content/aquasense_original_reference')  # Choose a new directory.
assert IMAGES, 'Select actual original fish files; synthetic fixtures cannot satisfy this task.'
assert PREPROCESSOR.is_file(), 'Supply the actual original preprocessing function, not a guessed loader.'
assert PROVENANCE.is_file(), 'Record original preprocessing/dataset provenance.'
assert not OUTPUT.exists() and not Path(str(OUTPUT) + '.zip').exists()

subprocess.run([
    sys.executable, '/content/export_gills_original_reference.py',
    '--model', str(MODEL), '--images', *map(str, IMAGES),
    '--preprocessor', str(PREPROCESSOR), '--provenance', str(PROVENANCE),
    '--output', str(OUTPUT),
], check=True)
archive = shutil.make_archive(str(OUTPUT), 'zip', root_dir=OUTPUT)
from google.colab import files
files.download(archive)
```

The exact exported bundle contains:

```text
reference_bundle.json             # Model/runtime/policy, image identities, scores and decisions
bundle_hashes.json                # SHA-256 inventory of exported evidence
original_preprocessing.py         # Exact supplied preprocessing source
images/000.jpg (or .jpeg/.png)     # Exact original encoded bytes, one numbered file per input
tensors/000.f32                   # Canonical little-endian float32 [1,224,224,3], 602112 bytes
```

The exporter uses the actual TFLite interpreter on the pinned model, validates
real input/output tensor metadata, and records the three named output scores,
raw class, experimental decision and TensorFlow version. It validates the callback’s
dtype, shape, finite raw range and reported orientation without implementing a
guessed decoder. Keep actual source helpers/notebook dependencies available in
Colab; include only preprocessing code, never credential cells, in the bundle.

After downloading and extracting to a new local directory such as
`build/physical-acceptance/original-reference`:

```powershell
python tools/verify_gills_reference_bundle.py build/physical-acceptance/original-reference
python -m http.server 43187 --bind 127.0.0.1 --directory build/physical-acceptance/original-reference
# Keep that server in its own terminal. Then, with the authorized device:
& "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s f4319ad2 reverse tcp:43187 tcp:43187
```

`integration_test/gills_original_image_parity_test.dart` is the dedicated Android
diagnostic entry point. Build it with
`--target=integration_test/gills_original_image_parity_test.dart` and
`--dart-define=AQUASENSE_ORIGINAL_REFERENCE_URL=http://127.0.0.1:43187/reference_bundle.json`.
It has no Firebase/Supabase initialization or persistence. Before building any
diagnostic APK, preserve the verified main APK in a separate local path. Install
the diagnostic only with explicit `adb install -r` after checking the same package
and certificate; never use an automatic uninstall/data-clear fallback. After
testing, restore the preserved main APK with `install -r`. Keep the existing app
data and sign-in intact. No diagnostic APK has been installed in this continuation.

The diagnostic test verifies original image/tensor/source hashes, model identity,
actual Android tensor shape/type/runtime, oriented dimensions, resized dimensions,
RGB/range/embedded-normalization contract, all tensor values, all three output
scores, raw class and the locked experimental threshold decision. It separately
compares (a) canonical Colab tensor → Android runtime and (b) actual Flutter
preprocessing of the original bytes → Android runtime, to separate decoder/resize
differences from interpreter differences. It records maximum/mean absolute
differences, elements outside tolerance and both tensor hashes. Its tolerances are
**1e-4 for scores** (supplied export tolerance) and **1e-3 raw RGB units for tensors**
(explicit local software acceptance tolerance, not a supplied scientific metric).
Image bytes must match exactly. Equal-within-tolerance tensors are not reported
as byte-identical if their hashes differ. Original-image parity is not a food
safety or independently validated freshness claim even if all comparisons pass.

Measured reports are emitted as `AQUASENSE_ORIGINAL_PARITY <JSON>` and through
the integration binding’s `reportData`. Missing original files fail explicitly;
the harness does not substitute synthetic images. The local bundle verifier
checks integrity and decisions only and explicitly reports
`android_parity_executed: false`.

## Bangus inference investigation and updated physical evidence

This section supersedes the earlier initial physical PENDING/BLOCKED observations
where newer evidence is explicitly recorded below. No model weights, experimental
threshold, official-classification permission, production rules, sensor modes,
calibration, firmware or Wi-Fi credentials were changed.

### Confirmed cause of the misleading result display

The original installed app's accepted Bangus result showed **Experimental AI
prediction: Spoiled**, **97.9%**, **Inference completed**, model
`3.0.0-experimental`, and selected part Gills. Its large primary result was
nevertheless **Unable to classify**, because that primary label displayed the
official verdict, which must remain Inconclusive. Thus a completed experimental
prediction could look like failed model execution. This is a confirmed UI
presentation defect; it is not evidence of a disconnected interpreter. The
accepted result's Image Source was **Gallery**, despite the earlier request for
a phone-camera test. A direct camera test must be identified by actual source
diagnostics rather than inferred from the user's description.

Evidence: `build/physical-acceptance/bangus-result-before-fix.png` and its private
UI dump. The old screen exposed only the maximum score; the other two scores
from that historical invocation were not captured and are not reconstructed.
Earlier Gallery evidence separately showed Spoiled at 99.4% on a different image.
Neither score establishes actual specimen freshness or a calibrated probability.

The primary card now explicitly displays **Experimental AI prediction** and its
thresholded prediction. **Official result: Inconclusive** remains a separate,
explicit label. An expandable Inference diagnostics panel exposes actual image
hash, source, selected part, model identity/version, interpreter initialization,
invocation and closure, real tensor metadata, prepared tensor hash/range, all
three output scores, leading class, maximum, fixed 0.85 decision and the exact
experimental abstention reason. It separately explains official Inconclusive.
Only real native worker events set execution/initialization flags; quality
rejections and runtime failures do not invent scores or claim execution.

Camera, Gallery and ESP32 capture all still enter `CameraScreen._analyze` →
`AiInferenceService.analyze` → `VisualInspectionService.prepare` → manifest
verification → hash-verified native Gills runtime. Gills routing uses the fixed
Gills V3 enum entry. Image checks and optional ROI descriptors do not assign a
freshness class. Eyes and both Scales routes remain disabled. The preprocessing
algorithm is unchanged: still JPEG/PNG checks, baked EXIF then explicit user
rotation, RGB half-pixel bilinear 224x224 float32, raw 0–255; the graph embeds
`x / 127.5 - 1`. Manifest equivalence is verified; original Colab decoder and
orientation equivalence remains a reference-fixture gate.

### Installed APK and exact image integrity

The actual original installed `base.apk` was pulled and inspected, not merely
the workspace's candidate APK. Its SHA-256 was
`a54ecb63d6e716b822140d0c4748f8b8723bf7c284dca930d573df8b60b88107`.
Its embedded `aquasense_gills_v3_model.tflite` was 9,563,456 bytes and SHA-256
`dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e`,
matching the independently supplied trained-model checksum. The manifest hash
was `e59bd95075b9cb14ec324f362974ef881ce99e1cf386846056be996d849ef100`.
Evidence: `installed-apk-model-verification.json`.

The diagnostic main-app APK is 267,628,635 bytes, SHA-256
`2c751e611f9e3d0f829f9c11897f1b2e48f1fc3cbcb5f080d02055cfcdf42e5e`.
Package, unchanged signing certificate, unchanged model/manifest and preserved
original APK were checked before `adb install -r`, which returned **Success**.
`sha256sum` of the newly installed phone `base.apk` independently matched this
rebuilt APK. No uninstall or app-data clear occurred. The authenticated Dashboard
was available afterward, showing 16 inspections at that observation. A launch
wait again timed out; the subsequently rendered authenticated UI is the actual
startup evidence. Evidence: `inference-diagnostics-apk-integrity.json`,
`updated-installed-apk-sha256.json`, `adb-install-inference-diagnostics.log` and
`updated-startup.png`, all under `build/physical-acceptance`.

The exact accepted Bangus model-input JPEG was preserved from its image-picker
cache: 42,583 bytes, SHA-256
`b34d4bccaa20c5d0a37997fbde8ecdc9e5ed3b154d4dfa5810d185ecf29daa54`.
It is named `android-camera-exact-input.jpg` locally for historical troubleshooting;
that filename is **not** source provenance: the actual old result says Gallery.
The original picker source was 103,549 bytes, SHA-256
`ddae7a0d31ff281bbc9558f4a63f4d9070841432705307445b2805e57b8731be`.
Only these selected image files were copied with `run-as`; no credential or auth
cache was extracted. The user explicitly turned Auto-save OFF for repeat testing
and required no duplicate History records. A local copy of that original source
was placed at `Pictures/AquaSenseAcceptance/bangus-gills-source.jpg` for selection.
The actual rerun input hash must be checked before claiming identical-input parity.
The picker can resize/re-encode at quality 90/max 1920; a same-looking image or a
Supabase thumbnail is insufficient evidence of identical model input.

### Real storage and ESP32 evidence already obtained

An authorized actual Gallery Gills inspection auto-saved before diagnostic
repeats: primary Firebase record saved and Firestore synchronization completed.
History displayed its actual gills image, Gills V3 filename/version/hash,
Gallery source, dimensions 1920x1280, experimental Spoiled 99.4%, official
Inconclusive, and a private owner/part/record JPEG storage path. The Saved to
History action was disabled for that saved image. The app's production save path
requires upload plus authenticated readback/hash verification before committing
the image reference; the actual History preview then read the private object.
No fake inspection fixture was written to production.

Anonymous authenticated-object and public-object URL probes both denied access
to that actual private image (HTTP 400 wrapping storage 404/NoSuchKey and
NoSuchBucket respectively). This is actual anonymous-denial evidence, not proof
of a second authenticated owner's denial. Cross-owner and forced retry failure
acceptance remain unperformed on production accounts. See
`supabase-anonymous-access.json`, `android-inspection-history-details.png` and
`android-history-model-storage.png`; private raw identifiers/logs are not published.

The corrected camera IP **192.168.1.8** supersedes 192.168.1.11. Actual network
tests retrieved `http://192.168.1.8/capture`: HTTP 200 `image/jpeg`, 12,541 bytes,
640x480, SHA-256
`4cbae23bbc4afb9050651bbdb46d81887118ca87f77dc43ffff4d93d5cb8d6a6`.
Port 81 `/capture` returned 404. Port 81 `/stream` returned 200 multipart MJPEG;
the probe read 1024 bytes then closed its connection. The frame showed the
surrounding workspace, so it was not saved or classified as a fish inspection.
The observed routes match standard server behavior; they do not establish the
installed firmware's exact source identity. The repository's secured sketch has
different routes/authentication. The user configured Standard mode with capture
`:80/capture`, stream base `:81`, control base `:80`; no firmware/credentials were
changed. Real ESP32 fish inference/save/History acceptance remains pending while
the Bangus investigation takes priority.

### Corrections and validation in this investigation

- Application changes: `lib/models/experimental_ai.dart`,
  `lib/services/ai/ai_runtime.dart`, `lib/services/ai/ai_runtime_native.dart`,
  `lib/services/ai_inference_service.dart`, `lib/screens/camera_screen.dart`,
  new `lib/widgets/ai_inference_diagnostics.dart`.
- Physical small-phone History result-row overflow (7.8 pixels) was also fixed
  in `lib/screens/history_screen.dart` using wrapping text, with wrapping pager
  controls. It was reproduced on the real device and covered at widths
  320/360/390 with enlarged text.
- Regression coverage: `test/ai_inference_diagnostics_test.dart`, enhanced
  `test/gills_v3_native_test.dart`, updated explicit official-label assertion in
  `test/esp32_camera_capture_flow_test.dart`, and
  `test/history_details_responsive_test.dart`.
- `flutter test --no-pub`: **226 tests passed** (1m02s), including actual desktop
  native model execution, initialization/tensor/hash/closure evidence, fixed
  thresholds, disabled models, stale-result/cancellation, camera, cloud, sensor
  safeguards, responsive layouts and separate official/experimental outputs.
- `flutter analyze --no-pub`: **No issues found** (46.7s).
- Android debug APK build: **PASSED**, assembleDebug 69.6s, subsequent same-signer
  preserving-data installation **PASSED**. Model/config package verification:
  **46 checks PASSED**, authorized local config baseline unchanged.
- Python original-reference exporter/verifier contract tests: **9 passed**.
  These software tests are not original fish-image parity.
- Original-reference helper moved to `test/support/original_parity_contract.dart`
  so both unit tests and the Android integration harness share it. A browser run
  initially failed because its compiler could not resolve a helper outside the
  test directory; no model behavior was changed to address that test-path issue.

### Actual physical Android Bangus run: model execution PASSED

The user selected `bangus-gills-source.jpg` with Auto-save OFF and confirmed the
updated experimental card and completed invocation. ADB expanded the actual app
diagnostics and extracted their full JSON through the UI accessibility hierarchy.
App-only logcat still exposed no diagnostic markers; the following values are
from the physical app's expanded JSON, not inferred from missing logs or copied
from desktop expectations. Evidence: `bangus-gallery-android-inference.json`,
`expanded-inference-private.txt`, `bangus-updated-result.png`.

| Required diagnostic | Actual Android value |
| --- | --- |
| Image source / selected part | Gallery / Gills |
| Model filename | `aquasense_gills_v3_model.tflite` |
| Model version | `3.0.0-experimental` |
| Runtime | `flutter_litert 4.2.0 / LiteRT 2.23.0 / CPU` |
| Model SHA-256 | `dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e` |
| Interpreter initialized / actual invocation executed / closed | true / true / true |
| Input tensor | float32 `[1,224,224,3]`, RGB; 150,528 elements |
| Required / observed input pixel range | `[0,255]` / `[0.0,254.29591369628906]` |
| Output tensor | float32 `[1,3]` |
| Original oriented image / user rotation | 800x533 / 0 quarter-turns |
| Resize / normalization | Half-pixel bilinear 224x224 / embedded `x / 127.5 - 1`, no external normalization |
| Class mapping | Fresh=0, Moderate=1, Spoiled=2 |
| Fresh output score | `0.0003184585366398096` |
| Moderate output score | `0.020728781819343567` |
| Spoiled output score | `0.9789527654647827` |
| Highest-scoring class / maximum | Spoiled / `0.9789527654647827` (97.8952765%, displayed 97.9%) |
| Confidence threshold / decision | 0.85 / accepted experimental Spoiled |
| Exact experimental Inconclusive reason | None; this run did not abstain |
| Official result / exact reason | Inconclusive / independent freshness validation pending; official classification disabled |
| Accepted image SHA-256 | `b34d4bccaa20c5d0a37997fbde8ecdc9e5ed3b154d4dfa5810d185ecf29daa54` |
| Prepared tensor SHA-256 | `7b375517611d0e98f247c62b2ed4d5d0a6342a91ecea1c239fc58df868b57483` |

The repeat input JPEG is **byte-identical** to the preserved prior 97.9% input.
The same exact JPEG was independently processed and run through the real Windows
native model: Fresh `0.0003184585366398096`, Moderate `0.02072879672050476`,
Spoiled `0.9789527654647827`, initialized/executed/closed true. Windows used LiteRT
2.21.0. Its prepared tensor SHA-256 equals the physical Android tensor hash, so
the full tensor bytes match, not just the dimensions or visible image. Maximum
absolute score difference was **1.4901161193847656e-08**, below the existing
export score tolerance 1e-4; raw class and 0.85 decision agree.
Evidence: `bangus-desktop-inference.json`, `bangus-android-desktop-comparison.json`,
`bangus-desktop-test.log` (one actual-image diagnostic plus four parity-contract
tests passed). The desktop diagnostic is kept under ignored build evidence and
does not send anything to Firebase or Supabase.

This demonstrates actual trained-model routing, asset loading, native Android
initialization and invocation, verified mapping, byte-identical cross-platform
application preprocessing and correct separate experimental display for this
image. The high Spoiled output is produced by the pinned model; no placeholder,
heuristic or unconditional experimental Inconclusive fallback produced it.
It does **not** prove agreement with the original TensorFlow JPEG decoder or
independent specimen freshness. A model generalization error cannot yet be
declared the exact cause without the original Keras/Colab comparison and an
independent freshness reference. No label swap, retraining or threshold change
is justified by a visual impression of this image alone.

History was checked afterward: **16 AI Image Inspections**, **0 Hardware pH
Readings**, **0 Confirmed pH Measurements**, **0 Legacy Image Analysis**. The AI
count matches the authenticated pre-repeat Dashboard count of 16. No duplicate
record was created by this Auto-save-off repeat. Missing pH remained N/A;
no measurement, FISH/LIVE activation or calibration change was invented.
Evidence: `history-after-diagnostic.png` and its private hierarchy dump.
Auto-save remains OFF as the user requested for diagnostic repeats.

### Original notebook now identified; exact Colab comparison prepared

The user supplied the updated local original notebook location, resolving the
earlier missing preprocessing-source blocker:
`docs/ai_training/AquaSense_Model_Validation.ipynb`. It was inspected without
executing or modifying any training cell. Its observed local SHA-256 is
`0c9376769e2b48edc879273a82f40fb11f1196984b91f3d9be4aa1f8e04498c5`.
Git marks this notebook modified by the user's supplied local update; those
changes were retained and are not implementation changes made in this investigation.

- STEP 45A, zero-based cell 148, freezes `PHASE1_MODEL.name`,
  `selected_training_phase: 1` and Fresh=0/Moderate=1/Spoiled=2.
- STEP 46B, cell 150, loads `lock['selected_model']` and creates an export wrapper
  with `model(inputs, training=False)`, disabling training-only augmentation and
  dropout. It performs float32 conversion with no quantization. **These export
  cells were read, not executed in this investigation.**
- The independently verified manifest specifies selected phase 1. The verified
  parity report identifies **`aquasense_gills_v3_phase1_best.keras`**, SHA-256
  `e0f47d474b6ebe7b8a6bf6a6b829d034c32a4cb344066aee985f088f5c6dc67a`.
  Phase 2 is preserved and is not the selected export source.
- Training STEP 42B, Phase 1 validation STEP 43B, reserved-test STEP 46A and
  export STEP 46B use TensorFlow RGB `decode_image(channels=3,
  expand_animations=False)`, float bilinear resize, float32 raw pixels. Phase 1
  embeds `Rescaling(1/127.5, offset=-1)` inside the model.
- **Orientation distinction:** those original functions have no EXIF transpose.
  The app bakes EXIF and user rotation. The exact Bangus input has EXIF
  orientation 0 (no effective rotation), dimensions 800x533 and no user rotation;
  its original picker source has no EXIF orientation tag. Thus EXIF policy does
  not explain this particular 97.9% result. Agreement for rotated EXIF fixtures
  is still an explicit compatibility limitation. No orientation policy was
  silently changed before measuring TensorFlow reference differences.

`tools/gills_v3_notebook_preprocessing.py` contains the exact verbatim STEP 46B
`preprocess_image` function plus a byte-input diagnostic adapter. Its original
function is AST/source tested against cell 150, whose source SHA-256 is
`b9c8c3f2f4a2868edad37eadc8e2c355d5382aba1b5e151744765992f5e538c2`.
The adapter preserves the actual original path-based function using a temporary
file in Colab. It does not guess a different decoder or add EXIF normalization.

The original Keras checkpoints remain in the user's Google Drive:

```text
/content/gdrive/MyDrive/AquaSense_Gills_V3_Training/aquasense_gills_v3_phase1_best.keras
/content/gdrive/MyDrive/AquaSense_Gills_V3_Training/aquasense_gills_v3_phase2_best.keras
```

No `.keras` or `.h5` weights are available in this local repository, and local
Python has no TensorFlow installation. The original Drive files have not been
downloaded or executed here. The backup location supplied by the user is
`/content/gdrive/MyDrive/AquaSense_AI_Model_Backups/AquaSense_AI_Backup_20261130_041303_408279.zip`;
it has not been accessed or altered. If recovery is needed, extract selected
original files into a separate directory and verify the pinned hashes before use.

The executable deliverables are:

1. `docs/ai_integration/AquaSense_Bangus_Colab_Verification.ipynb` — a new,
   verification-only Colab notebook, **not a modification of the training notebook**.
   Both executable cells compile locally. Required notebook fields/cell IDs were
   checked; the optional `nbformat` validator is not installed locally.
2. `tools/compare_gills_bangus_colab.py` — hash-checks the original Phase 1
   checkpoint, model lock, manifest, TFLite and parity report. Requires original
   TensorFlow 2.21.0, executes Keras strictly with `training=False`, checks embedded
   normalization and actual TFLite metadata. Runs both original models on (a) the
   exact application tensor and (b) the exact JPEG through original preprocessing.
   Reports all scores, classes, fixed 0.85 decisions, hashes, orientation and full
   array/score errors. A mismatching comparison is recorded without inventing a
   successful parity result or automatically modifying any model.
3. `build/physical-acceptance/colab/bangus-gills-verification.zip` — 443,997 bytes,
   SHA-256 `c0d03d4f21978a172f3ce365f0d8689b7710f8781acc9dd88eacbf90e8416049`.
   Contains the exact input, USB-observed Android diagnostic record, original
   preprocessing/provenance, comparator and application tensor. The tensor file
   was reproduced on desktop and matches the Android-reported full-byte hash;
   it was not directly exported from interpreter memory. Contains no credentials,
   account identifiers, unrelated photos or model weights. Its inventory is a
   local integrity record, not independently supplied original provenance.

**Exact user steps:** Open the new verification notebook in Google Colab using
the original TensorFlow 2.21.0 environment. Run only its two executable cells.
Authorize your own Drive mount at `/content/gdrive`, then upload the ZIP above
when the first cell prompts. The second cell runs the comparator in a fresh CPU
subprocess and downloads **`bangus-colab-comparison.json`**. It writes only a new
report under a new `/content/aquasense_bangus_verification_<timestamp>` directory;
the original Drive files stay read-only. Missing/wrong-hash files, wrong TensorFlow
version, invalid tensors or outputs stop execution. Do not run all cells of the
original training notebook. No retraining is proposed as necessary at this point.

Interpret the measured report before changing anything:

- If canonical app-tensor Keras/TFLite/Android scores agree, the export/runtime
  stages agree for this input. If original TensorFlow preprocessing also retains
  Spoiled, investigate specimen labels, capture domain and generalization using
  independently referenced fish images; do not call the prediction scientifically
  wrong or right based only on visible redness.
- If canonical app-tensor scores diverge, inspect original checkpoint/export/runtime
  evidence first. If original preprocessing changes the output, inspect the actual
  decoder, interpolation and orientation errors before adjusting app preprocessing.
  Small tensor differences that leave the prediction unchanged are recorded as
  such rather than asserted to explain the class.
- Score tolerance remains **1e-4** from the original export report. Tensor tolerance
  remains the explicitly local **1e-3 raw RGB** diagnostic tolerance. Neither is
  silently relaxed to obtain parity.

### Final locally verifiable checks and current acceptance status

Python now reports **20 tests passed**, including five new comparator/source
contracts and the prior exporter/verifier/integrity tests. The comparator checks
wrong-model, unexecuted-interpreter, class-map and threshold drift as failures.
The original preprocessing function is verified verbatim against the notebook.
`py_compile` passes for both new Python modules; notebook code cells compile.
The four Dart parity contracts passed after moving their shared helper under
`test/support`; the native full regression remains **226 passed**.
Final `flutter analyze --no-pub`: **No issues found** (31.4s), recorded in
`final-diagnostics-analyze.log`. The packaged real Android evidence validates
against the comparator's input/metadata/decision guards; all ZIP files and its
inventory/notebook checksum pin match. Gills and all three preserved legacy
model assets still match their pinned original SHA-256 values.

Fresh Chrome testing is **BLOCKED at harness loading**: an initial run exposed
the corrected test-helper path issue; subsequent application and focused runs
remained at `00:00 +0: loading ...` without completing tests. Only the verified
owned stalled Dart test runners were stopped. No user's Chrome process was
stopped. These attempts are not reported as passed, and earlier Step 49 browser
results are historical evidence only. Logs: `diagnostics-chrome-tests.log`,
`diagnostics-chrome-focused.log`. This does not replace the physical Android
and native results recorded above.

| Task | Current status | Actual result / remaining work |
| --- | --- | --- |
| 1 Android connection/install/startup | PASSED | Authorized vivo 1906; same-signer `install -r`; installed APK readback hash matches; sign-in/data retained. |
| 2 Physical AI inference | PENDING | Actual Gallery Gills execution, all scores, real metadata/init/close, 0.85 gate and display PASSED. Direct smartphone-camera source and other requested physical transitions still need distinct runs; automated routing/disabled-model/stale guards pass. |
| 3 Original Keras/TFLite/Android parity | BLOCKED | Original checkpoint/source identified; exact-input Colab notebook and ZIP prepared. Original Drive models/TF comparison must be executed by user or made locally available; Android/Windows agreement is not substituted for this. |
| 4 Private image storage acceptance | PENDING | Actual authenticated save/sync/private History readback and anonymous denial PASSED. Cross-owner production account and forced failure/retry scenarios not exercised. Diagnostic repeat count stayed 16. |
| 5 ESP32-CAM acceptance | PENDING | Corrected 192.168.1.8 capture and stream retrieval PASSED. Actual fish capture/inference/save/History still pending, deferred behind the user's Bangus investigation priority. |
| 6 Legitimate pH association | BLOCKED | Zero hardware/confirmed measurements available; N/A verified. Automated association/sensor safeguards pass; no live specimen association fabricated or mode enabled. |
| 7 Final regression | PENDING | Native 226 tests, Python 20 tests, analyzer, APK build/install and physical Gallery/history evidence pass. Fresh Chrome harness is blocked; remaining physical hardware flows unperformed. |
| 8 Documentation | PASSED | Actual results, modified files, explicit limitations, per-run diagnostics and Colab verification deliverables recorded here. |

Additional files for the original-reference/Colab workflow:
`tools/export_gills_original_reference.py`, `tools/verify_gills_reference_bundle.py`,
their tests, `integration_test/gills_original_image_parity_test.dart`,
`test/support/original_parity_contract.dart`, `test/original_parity_contract_test.dart`,
`tools/gills_v3_notebook_preprocessing.py`, `tools/compare_gills_bangus_colab.py`,
`tools/test_compare_gills_bangus_colab.py` and the new verification notebook.
Original model artifacts, hash inventory, training notebook, backend security
policies, sensor firmware/configuration and existing records were preserved.

## Critical classification repair — original notebook preprocessing parity

This continuation addresses the new critical repair request using the updated
training notebook as the primary reference. The notebook SHA-256 remains
`0c9376769e2b48edc879273a82f40fb11f1196984b91f3d9be4aa1f8e04498c5`.
No notebook cell was executed or edited. Only the previously extracted, verbatim
STEP 46B preprocessing function was executed in a separate diagnostic process.
No training, conversion, checkpoint change or threshold selection was performed.

### Architecture, mapping, normalization and evaluation audit

The selected export source remains **Phase 1 best**,
`aquasense_gills_v3_phase1_best.keras`, SHA-256
`e0f47d474b6ebe7b8a6bf6a6b829d034c32a4cb344066aee985f088f5c6dc67a`.
The notebook's STEP 45A freezes that model and 0.85 using validation data;
STEP 46B loads the frozen choice and explicitly calls `model(inputs,
training=False)` before float32 built-in-op TFLite export. Phase 2 is not substituted.

Phase 1 uses ImageNet MobileNetV2 with its backbone frozen, embedded
`Rescaling(1/127.5, offset=-1)`, global average pooling, Dense(128, relu),
Dropout(0.30), and Dense(3, softmax). Training-only horizontal flips, rotation
0.05 and zoom 0.05 are disabled by inference mode. Class weights already use
inverse training-class frequency; missing class weighting is not established as
a cause. The original normalization is inside the graph, not an additional
Flutter division. The original class order is exactly Fresh=0, Moderate=1,
Spoiled=2. Runtime tensor/manifest guards and pinned model bytes agree with this.

Verified reports retain 98.67% training / 90.65% validation accuracy and reserved
test 96/105 correct (91.43%), 21 groups, macro F1 0.8444. Reserved supports are
14 Fresh, 6 Moderate and 85 Spoiled. Ninety test images met 0.85 with zero recorded
accepted errors in that internal set. Those counts do not establish independent
Bangus field accuracy or physical specimen identity. The manifest explicitly
leaves independent specimen, wrong-part and non-fish validation pending.

### Measured discrepancy: JPEG decoding and float32 resize arithmetic

An isolated workspace Python 3.12 / TensorFlow **2.21.0** environment was created
under `build/critical-ai/tf-env`; global Python and the original notebook were
unchanged. The exact original STEP 46B function and original hash-verified TFLite
were actually run on the accepted 42,583-byte Bangus JPEG, SHA-256
`b34d4bccaa20c5d0a37997fbde8ecdc9e5ed3b154d4dfa5810d185ecf29daa54`.
This is actual local TensorFlow execution, **not a claimed Google Colab session
or original Keras checkpoint execution**.

| Execution on the exact same JPEG | Fresh | Moderate | Spoiled | Decision at 0.85 |
| --- | --- | --- | --- | --- |
| Previous physical Android | 0.0003184585366398096 | 0.020728781819343567 | 0.9789527654647827 | Spoiled |
| Original TF 2.21 TFLite, same old application tensor | 0.0003184558590874076 | 0.02072860486805439 | 0.9789528846740723 | Spoiled |
| Original TF 2.21 TFLite, original notebook preprocessing | 0.00039874218055047095 | 0.03158540651202202 | 0.9680159091949463 | Spoiled |
| Corrected Flutter Windows pipeline | 0.0003987360105384141 | 0.031585559248924255 | 0.9680156707763672 | Spoiled |

All these actual model invocations initialized their interpreter and executed
the pinned `aquasense_gills_v3_model.tflite`, version 3.0.0-experimental. Inputs
were RGB float32 `[1,224,224,3]`; outputs float32 `[1,3]`. The old application
tensor ranged 0..254.29591369628906; original/corrected tensors range 0..254.
Each accepted experimental decision has no experimental Inconclusive reason.
The official result is Inconclusive because independent validation remains
pending and official classification is disabled. None is a confirmed specimen
freshness label. The first and fourth Flutter records explicitly verify native
interpreter closure; these values are retained in their full JSON evidence.

On the **same old tensor**, TF TFLite versus Android differed by at most
1.7695128917694092e-07, well below 1e-4. Thus mapping or interpreter execution
does not explain the discrepancy. The original JPEG decoder's raw pixels
differed from Dart `image` by up to **12 RGB levels**, mean absolute 0.92605.
Using identical TF-decoded pixels, the old double-precision interpolation
differed from TF float32 by at most **0.00225830078125**. Combined tensor errors
were maximum **7.8591766357421875**, mean **0.8557558701465997**; 138,951 of
150,528 elements exceeded the original local 0.001 raw-RGB diagnostic tolerance.
No tolerance was relaxed to declare a pass.

The prior tensor hash was
`7b375517611d0e98f247c62b2ed4d5d0a6342a91ecea1c239fc58df868b57483`;
the actual original TF tensor hash is
`1e4abd1dcb4a6fac638f9efc0133965420d34a782189de19689d975ea051a00d`.
The corrected native decoder produces the **identical decoded RGB bytes**
(SHA-256 `ebf93b9b75f7f648aeaf4b96f312be374dd8e97024d55ce514bf6c0c9da64a9d`)
and the corrected resize produces the **identical full tensor bytes**, maximum
and mean error **0.0**, on the actual Bangus image. Corrected Flutter's measured
tensor hash also equals the TF tensor hash. Its model score differences are
ordinary runtime differences within 1e-4; its decision remains Spoiled at 96.80%.

Evidence: `build/critical-ai/{bangus-tensorflow-reference.json,
native_tensor_parity.json,corrected-flutter-inference.json,
tf-decoded-rgb.bin,tf-original-input.f32}` and
`build/physical-acceptance/{critical-tf-reference.log,
critical-native-pipeline-tests.log,critical-input-stage-test.log}`. Original
pre-repair Android and desktop evidence was retained separately; corrected runs
do not replace or relabel the original measurements.

### Verified implementation corrections

1. **JPEG decoder:** native `libjpeg-turbo 2.1.4` with JDCT_IFAST, fancy chroma
   upsampling, RGB output and no EXIF transpose matches the original TensorFlow
   decoder. The unchanged source archive and SHA-256 are exactly those pinned by
   [TensorFlow 2.21.0](https://github.com/tensorflow/tensorflow/blob/v2.21.0/third_party/jpeg/workspace.bzl).
   Decoder settings follow the original
   [DecodeImage implementation](https://github.com/tensorflow/tensorflow/blob/v2.21.0/tensorflow/core/kernels/image/decode_image_op.cc)
   and [JPEG defaults](https://github.com/tensorflow/tensorflow/blob/v2.21.0/tensorflow/core/lib/jpeg/jpeg_mem.h).
   Native size/dimension checks precede scanline allocation; corrupt/truncated
   inputs fail closed and buffers are released on success and failure. Missing
   native preprocessing is an explicit unavailable result, not a silent fallback.
2. **Resize:** float32 half-pixel coordinates and intermediates now match actual
   TensorFlow bilinear values without output quantization or external model
   normalization. Floating-point contraction is disabled for reproducibility.
3. **EXIF:** Gills now follows stored pixel orientation like the original
   notebook. The Dart JPEG decoder itself applied EXIF before returning pixels,
   so changing a decoded tag alone was insufficient; the verified native decoder
   avoids that transform. Gills preview and ROI coordinates use the same policy.
   Explicit user rotation remains visible in diagnostics. Eyes/Scales retain
   their previous preview orientation handling and remain disabled for inference.
4. **PNG:** default TF `decode_image` returns uint8; PNG16 uses high bytes rather
   than full-range floating normalization. PNG RGB/RGBA behavior is independently
   covered by actual original-function tensor references.
5. **Acquisition:** Camera/Gallery previously requested max1920 and quality90,
   silently resizing/recompressing input before inference. Those options were
   removed. The installed picker implementation returns original bytes when no
   resize/recompression is requested. Existing 10 MiB/16-million-pixel guards
   remain; large images fail with an explanatory result instead of silently
   changing the image. ESP32 already supplies original capture bytes and enters
   the same verified service/runtime.
6. **Framing:** the main preview previously used BoxFit.cover while the model
   used the full image, making some input content invisible. It now contains the
   full image and explains that hands, body and background contribute to the
   prediction. A user-selected **Gills framing preview** shows only that chosen
   region for visual review. It is explicitly display-only; inference still uses
   the full image. No unvalidated cropped-inference pipeline was introduced.
7. **Presentation:** experimental predictions remain prominent, official
   Inconclusive and independent validation remain separate. The reusable details
   widget now puts the experimental panel first and labels the official panel
   Inconclusive instead of prominently claiming Unable to classify. That message
   is reserved for failed/unprocessable experimental runs. Basic image-check
   notes no longer incorrectly claim that no Gills model or verified mapping
   exists after a successful inference.

The 0.85 acceptance threshold, Fresh/Moderate/Spoiled indices, original model
bytes, disabled Eyes/Scales routes and disabled official classification were not
changed. Brightness/detail gates were preserved; no red-color heuristic,
automatic anatomy claim, fabricated prediction or confidence adjustment was added.

### Regression and build evidence

**234 Flutter tests passed** (1m05s). These include the real native trained model,
image quality/error limits, EXIF orientations 2–8, unchanged legacy preview
orientation, all-source shared routing/cancellation, Firebase/Supabase/history,
sensor safeguards, framing preview and responsive result UI. Six new independent
TensorFlow preprocessing fixtures (RGB/progressive/grayscale JPEG; RGB/RGBA/16-bit
PNG) match every tensor byte. A seventh test rejects corrupt, truncated and
oversized native JPEG inputs. The fixture generator executes no model or training;
its outputs are explicitly synthetic software references, not specimen evidence.
The Windows TF progressive encoder failed, so Pillow encoded only that fixture;
TensorFlow still independently decoded/preprocessed every reference image.

`flutter analyze --no-pub`: **No issues found** (71.1s).
Initial native Android build: **PASSED**, 208.2s. Final build after removing picker
recompression: **PASSED**, 64.5s. Existing Supabase client configuration was
supplied in memory; no keys are printed. Required native ABIs, trained model hash,
same package/certificate and dependency notices are checked before `install -r`.
The pre-repair APK remains backed up separately. Physical post-install output is
recorded below when collected; a build is not substituted for physical inference.

Changed application/build files in this repair:

```text
lib/services/visual_inspection_service.dart
lib/services/ai_inference_service.dart
lib/services/ai/gills_image_contract.dart
lib/services/ai/gills_image_native.dart
lib/services/ai/gills_image_web.dart
lib/screens/camera_screen.dart
lib/widgets/experimental_inspection_details.dart
lib/widgets/fish_region_selector.dart
lib/main.dart
pubspec.yaml
android/app/build.gradle.kts
windows/CMakeLists.txt
native/CMakeLists.txt, gills_jpeg.c, README.md, third_party/ (pinned source archive)
assets/licenses/ (upstream notices, bundled and registered)
```

Tests/tools: updated image-region, inference, visual-inspection, details,
region-selector and ESP capture tests; updated integration details assertions;
new `test/gills_preprocessing_reference_test.dart`,
`tools/generate_gills_preprocessing_reference.py` and
`docs/ai_integration/fixtures/gills_preprocessing_v3_tf221/` references.

### Interpretation and targeted model improvement plan

The verified implementation defects explain numerical confidence differences
and confusing presentation. They **do not explain away the Spoiled class**:
the original notebook preprocessing and original TFLite both produce Spoiled at
96.80% on this exact JPEG. An implementation-driven corrected Fresh label is not
supported and has not been fabricated. Original Keras/Google Colab execution is
still pending access to the original Drive checkpoint; the prepared verification
workflow performs that comparison without training or changing the frozen choice.

A visibly reddish appearance is not an independent freshness reference. If the
specimen is independently established Fresh and original Keras agrees with the
corrected original TFLite, this becomes a demonstrated model generalization or
label-reliability failure for that example. Until then, generalization is a
plausible investigation target, not a proven ground-truth error.

Before any separately approved training work:

- Freeze the present V3 hashes and diagnostics; run the original Phase 1 Keras
  checkpoint on the identical JPEG and canonical tensor using the verification
  notebook. Do not select Phase 2 merely to change this example's answer.
- Audit historical label provenance and near-duplicate/source grouping. Collect
  independently referenced Bangus specimens across phones, camera distances,
  lighting and backgrounds, with actual specimen IDs and legitimate measurement
  metadata. Avoid treating image redness or invented pH as a reference label.
- Evaluate per-class results and coverage on a separate field set; the internal
  reserved set has only 14 Fresh and 6 Moderate images. Class weights already
  exist, so assess data quantity/quality and capture-domain bias rather than
  assuming class weighting was omitted. Repeated photos of one fish stay in one
  split; no new tuning on the existing reserved test set.
- Compare full-frame and gills-focused datasets as separate, tracked experiments
  only after approval and independent validation of any crop protocol. Current
  framing controls deliberately do not change model input.
- If a gap is confirmed, propose a new version/checkpoint with separate frozen
  artifacts, validation and evaluation. Preserve V3, its 0.85 threshold and all
  official-disabled flags. No retraining has been executed or declared necessary
  solely from this image's appearance.

## Final root cause correction and V4 preparation

This section supersedes earlier pending original-Keras/Colab and corrected-phone
parity statements. Original trained artifacts and the original training notebook
were preserved. No training or original-notebook execution was performed.

### Completed original Colab comparison

The user's actual completed `bangus-colab-comparison.json` is preserved unchanged
as [bangus-colab-comparison-original.json](acceptance/bangus-colab-comparison-original.json).
Its SHA-256 is
`0c058eefb244f34123dd03c18b7589ae82057e670e7e744f3b404ae356f5b3d9`.
The adjacent provenance file records its local copy. The report verifies the
original Phase 1 Keras checkpoint and original TFLite identities. Original Keras
execution is evidenced by this completed user-supplied Colab report, not claimed
as a local execution of unavailable Drive Keras weights.

| Actual execution | Fresh score | Moderate score | Spoiled score | Experimental class |
| --- | ---: | ---: | ---: | --- |
| Original Keras, original Step 46B tensor | 0.0003987406671512872 | 0.03158537298440933 | 0.9680159091949463 | Spoiled |
| Original Colab TFLite, original tensor | 0.00039874218055047095 | 0.03158540651202202 | 0.9680159091949463 | Spoiled |
| Original Keras, old Android tensor | 0.00031845553894527256 | 0.020728589966893196 | 0.9789530038833618 | Spoiled |
| Colab TFLite, old Android tensor | 0.0003184558590874076 | 0.02072860486805439 | 0.9789528846740723 | Spoiled |
| Previous physical Android, old tensor | 0.0003184585366398096 | 0.020728781819343567 | 0.9789527654647827 | Spoiled |
| **Corrected physical Android, original tensor** | **0.00039873868809081614** | **0.031585607677698135** | **0.9680156707763672** | **Spoiled** |

The original versus old Android preprocessing discrepancy was real:
maximum raw-RGB difference `7.8591766357421875`, mean
`0.8557558701465997`, with 138,951 / 150,528 elements exceeding `0.001`.
The original and Android tensors previously had different JPEG decoding and
resize arithmetic, with an additional orientation-policy discrepancy for EXIF
images. External double normalization, a reversed class mapping, a substituted
model, or an unexecuted interpreter were not found. The original class order
and embedded normalization are correct.

### Corrected physical Android parity — PASSED

The user selected `Bangus_Gills_Exact_Parity.jpg`, expanded diagnostics, left
AquaSense foreground and kept Auto-save OFF. Actual diagnostics were retrieved
through ADB, preserved as
[android-corrected-exact-inference.json](acceptance/android-corrected-exact-inference.json),
and checked against the completed original report and locally executed original
Step 46B preprocessing/TFLite. The comparison is
[exact-image-corrected-parity.json](acceptance/exact-image-corrected-parity.json).

| Check | Actual result |
| --- | --- |
| Encoded source | Gallery, Gills, no explicit rotation; **42,583 bytes** |
| Image SHA-256 | `b34d4bccaa20c5d0a37997fbde8ecdc9e5ed3b154d4dfa5810d185ecf29daa54` |
| Original Colab and corrected Android full tensor SHA-256 | `1e4abd1dcb4a6fac638f9efc0133965420d34a782189de19689d975ea051a00d` |
| Tensor | RGB float32 `[1,224,224,3]`, 150,528 elements; observed raw range 0–254 |
| Decoder | libjpeg-turbo 2.1.4, JDCT_IFAST, fancy chroma upsampling, no EXIF transpose |
| Resize | TensorFlow float32 half-pixel bilinear, no integer output quantization |
| Normalization | Embedded `x / 127.5 - 1`; no external normalization |
| Maximum / mean tensor difference | **0 / 0**, from equality of complete device/reference tensor hashes |
| Elements outside raw-RGB tolerance 0.001 | **0** |
| Maximum score difference versus original Colab Keras or TFLite | **2.384185791015625e-07**, below 0.0001 |
| Interpreter | Initialized, actual invocation completed, closed; CPU LiteRT 2.23.0 |
| Model | `aquasense_gills_v3_model.tflite`, `3.0.0-experimental`, original SHA verified |
| Maximum score / threshold | 0.9680156707763672 / **0.85**; accepted experimental Spoiled |
| Experimental Inconclusive reason | None: inference and threshold decision succeeded |
| Official result / reason | Inconclusive / independent freshness validation pending |

The numerical zero for the physical tensor is derived from equality of complete
SHA-256 hashes, not a claim of exporting device memory. Separately, complete host
tensor arrays were compared elementwise with maximum/mean zero. The raw device
JSON retains `originalColabImageParityVerified:false`: the app did not have the
external Colab reference at runtime. External verification is recorded in the
comparison report; the original JSON was not altered to change this field.

The initially selected, visually similar `bangus-gills-source.jpg` was a different
103,549-byte JPEG, SHA-256
`ddae7a0d31ff281bbc9558f4a63f4d9070841432705307445b2805e57b8731be`.
It was not substituted for the exact Colab input. It independently passes against
the actual original TensorFlow function and TFLite, with full tensor hash
`87c052bec13af7869ee1c38c21a04613fc490753b5008c28e1ba86577800d171`,
zero tensor differences and maximum score delta `2.384185791015625e-07`.
Its Android Fresh/Moderate/Spoiled scores are respectively
`0.00030034472001716495`, `0.03066157177090645`, `0.9690380692481995`;
original TensorFlow TFLite scores are `0.00030034451629035175`,
`0.030661337077617645`, `0.9690383076667786`. See
[source-image-android-tensorflow-parity.json](acceptance/source-image-android-tensorflow-parity.json).
No original Keras run on this second JPEG is claimed.

Six additional software reference fixtures cover baseline RGB, progressive and
grayscale JPEG, and RGB, RGBA and 16-bit PNG. Every complete prepared tensor is
byte-identical to the actual original TensorFlow function. These are decoder/
resize regression fixtures, not fish validation data or freshness-accuracy
measurements. Negative corrupt/truncated/oversized JPEG and EXIF policy cases
are covered separately. The additional real JPEG above supplies the independent
second-image output comparison.

The verified corrections are the native pinned decoder and float32 resize,
original stored orientation, removal of picker recompression, consistent
full-frame preview, and separate experimental/official presentation described in
the preceding repair section. The exact fixed JPEG's Spoiled confidence changes
from 97.89528% to 96.80157% (−1.09371 percentage points); its class does not change.
Original Keras also predicts Spoiled with the original preprocessing. Therefore
the discrepancy explains numerical confidence differences but does not explain
the class on this example. Without independent freshness truth, neither an
incorrect label nor model generalization failure is conclusively established.

### V3 training and dataset audit: confirmed versus unresolved

Primary source: the user's updated original notebook, SHA-256
`0c9376769e2b48edc879273a82f40fb11f1196984b91f3d9be4aa1f8e04498c5`.
Its code was inspected read-only; all 359 code cells have no saved outputs.
Only the extracted original Step 46B preprocessing function was used for
diagnostics. Verified reports and the completed Colab report establish the
exported checkpoint; no original training or evaluation cell was rerun.

| Topic | Confirmed evidence | Remaining investigation |
| --- | --- | --- |
| Data structure | Notebook expects `AquaSense_Gills_Complete_Identity_Manifest.csv`, `AquaSense_Gills_Splits_V2.csv`, then `AquaSense_Gills_Splits_V3.csv` in MyDrive; V3 SHA `5b1baca66902f858c09a2ae88a8f37a6ca77abdedacd8507fa1af01833bab928` | Actual CSVs and image corpus are in Drive, unavailable locally for row/image verification |
| Split sizes | 528 training / 107 validation / 105 reserved images; 77 / 21 / 21 groups; total 740 images / 119 groups | Group identifiers do not independently prove physical fish identity |
| Imbalance | Reserved supports Fresh14, Moderate6, Spoiled85: 80.95% Spoiled and only six Moderate examples | Verify actual train/val distributions from source CSV; collect independently referenced deficient classes |
| Labels | Explicit Fresh0 / Moderate1 / Spoiled2; notebook uses inverse-frequency class weights | Freshness-reference provenance and incorrect historical labels are unverified, not confirmed errors |
| Architecture | ImageNet MobileNetV2, frozen Phase 1 backbone, embedded rescaling, GAP/Dense128/Dropout0.30/three-class softmax | Architecture alone does not establish field performance |
| Selection/export | Phase 1 best selected; inference-mode float32 TFLite, no quantization; Keras/TFLite/device agree on identical tensor | No evidence supports switching to Phase 2 to change this image's label |
| Accuracy gap | Reported training98.67424% / validation90.65421%, gap8.02004 percentage points; reserved96/105 correct, macro-F1 0.844415 | Suggests checking overfitting/domain shift; does not conclusively prove either |
| Duplicates/leakage | Code combines fish_group_id, original_group, split_group_id and exact image hashes, and asserts no known cross-split groups | Residual near duplicates, unknown same-fish identities and unrecorded source relationships require actual corpus review; leakage is not proven |
| Longitudinal fish groups | Original grouping requires single-label combined groups | A real same-fish time series can change freshness; V4 keeps mixed-label observations together instead of splitting them by label |
| Background/species/lighting | Model consumes the full encoded frame; test example includes hand/body/background | Dependence on those features, Bangus bias and lighting bias are suspected review targets, not measured causal findings |
| Gills visibility/capture domain | V3 manifest leaves independent specimen, wrong-part and non-fish validation pending | Audit actual gills visibility, crop/framing and historical versus phone/ESP32 capture distributions |
| Threshold | Fixed0.85; original internal test accepted90 with zero recorded accepted errors | Uncalibrated softmax and small internal test cannot establish independent accuracy or food safety |

The V4 workflow's first data stage performs the missing **read-only actual Drive
audit**: manifest SHA/schema, every image's hash/format/dimensions, actual class
counts, missing capture metadata, known cross-split groups, exact duplicate
label conflicts, perceptual duplicate candidates including cross-split pairs,
and original `training_config.json` against the notebook's contract. It stops on
integrity, known grouping or configuration inconsistencies and never repairs or
overwrites originals. Perceptual similarity alone is marked as a candidate.
Independent reference review is still necessary; software flags cannot prove
freshness truth or specimen identity.

### Prepared executable Gills V4 workflow and exact next Colab steps

Deliverables:

- [AquaSense_Gills_V4_Improvement.ipynb](../ai_training/AquaSense_Gills_V4_Improvement.ipynb): separate, unexecuted notebook; 13 code cells compiled successfully, no saved outputs.
- `build/critical-ai/gills-v4-preparation.zip`: 13,940 bytes; SHA-256 `999c09818937bf3a6e7e278e06e8a2b2e649c024f062ecdabcadf718972c320a`.
- `tools/gills_v4_workflow.py`: complete audit/review/split/training/selection/test/export implementation, bundled with pinned requirements.
- [gills_v4_preparation_integrity.json](../ai_training/gills_v4_preparation_integrity.json): notebook, bundle and per-file local integrity baselines.
- `tools/prepare_gills_v4_notebook.py`: reproducible notebook/bundle generator; does not train.

1. Open the **new V4 notebook** in Colab with a CPU runtime. Upload the preparation
   ZIP in cell1; verify its SHA and each enclosed source file. Install pinned
   dependencies. Restart the disposable Colab runtime if requested and rerun setup.
2. Mount Drive at `/content/gdrive`. Leave `TRAINING_APPROVED=False` and
   `RUN_FINE_TUNING=False`. Create a new
   `MyDrive/AquaSense_Gills_V4_Development/run_<UTC>/` and record its path. Before/
   after hashes protect original V3, EyesV4, ScalesV3, manifests, reports and backups.
3. Run the read-only legacy audit on the actual V3 manifest and images. Review
   `legacy_v3_audit.json` and `legacy_near_duplicate_candidates.csv`. Resolve source
   access/inconsistencies through review, not automatic original-file changes.
4. Collect new independently referenceable field images in
   `MyDrive/AquaSense_Gills_V4_Input/images/`. Use clear gills close-ups as the
   full frame across actual fish, Bangus and intended species, phone/ESP32 devices,
   lighting, distances and backgrounds. No hidden crop or color-derived label.
5. Generate the blank review template and save a reviewed COPY as
   `<run>/reviewed_labels.csv`. Record physical fish IDs, capture/session/source
   relationships, species/device/lighting/domain, verified gills visibility,
   qualified reference protocol/evidence/reviewer/date, and independently supported
   Fresh/Moderate/Spoiled labels. Uncertain or unreferenced examples stay excluded.
6. Review exclusion/duplicate reports. Keep all known same-fish, session, series,
   historical-group and conservative near-duplicate relationships in one split.
   Exclude the original V3 test and known related images from V4 development.
   New V4 reserved groups must be new-field captures unseen by V3. Freeze copied
   encoded images and a hash-locked manifest; originals remain untouched.
7. Default support requires at least five independent groups per class in each
   split, with at least three new-field groups per class in validation. Approximate
   70/15/15 targets may change to meet those constraints; actual counts are reported.
   Inadequate support stops preparation rather than relaxing grouping. These are
   minimum research proposals, not statistical proof of reliability.
8. **Stop before training until explicit approval.** If later approved, switch to
   a suitable GPU runtime, resume the printed run, and explicitly enable only new
   V4 training. The default false flag fails before model initialization/downloads.
   No original checkpoint is loaded into V4 training. Phase1 freezes ImageNet
   MobileNetV2; optional Phase2 fine-tunes the last20 layers at1e-5 while keeping
   BatchNormalization frozen/in inference mode.
9. Retain the corrected CPU TensorFlow2.21 decode/resize/raw-float contract and
   embedded normalization. Only conservative horizontal flips, rotation0.03 and
   zoom0.05 are proposed during training; avoid hue/saturation changes that alter
   diagnostic color. Use class weights, but prioritize better independent data.
10. Select the checkpoint using independent field validation, minimizing accepted
    Spoiled→Fresh first, then maximizing macro-F1/Spoiled recall. Plot actual
    learning histories. Screen0.85/0.90/0.95 diagnostically but keep exported0.85.
    Proposed research screens require Spoiled recall≥0.95, every class recall≥0.70,
    each class coverage≥0.50 and zero observed accepted Spoiled→Fresh. These are
    explicitly provisional, not validated scientific acceptance criteria.
11. Freeze checkpoint/config/manifest hashes before **one reserved evaluation**.
    Report confusion matrix, each class's recall/support, raw and accepted
    Spoiled→Fresh, coverage/abstention and species/device/lighting/domain breakdowns.
    No tuning after test access; zero observed errors do not guarantee safety.
12. Export only the locked new V4 float32 candidate after reserved evaluation.
    Generate validation-image/raw-tensor references and measure all three Keras/
    TFLite scores, top-class and0.85 decision parity (score tolerance0.0001).
    Physical Android V4 acceptance is a subsequent task with raw-RGB tolerance0.001.
    Its candidate manifest keeps experimental activation and official classification
    false. Passing local export parity cannot activate V4 or replace V3.
13. Verify protected original hashes and package only the new run's research
    results/reference fixtures. Training image snapshots are excluded from the
    results ZIP. The existing app, Firebase/Supabase, records, sensors and firmware
    are not modified by this notebook.

Frozen-backbone then low-learning-rate fine-tuning follows
[TensorFlow's transfer learning guidance](https://www.tensorflow.org/tutorials/images/transfer_learning).
Group isolation and validation-only selection address the risks described in
[grouped cross-validation](https://scikit-learn.org/stable/modules/cross_validation.html#cross-validation-iterators-for-grouped-data)
and [data leakage guidance](https://scikit-learn.org/stable/common_pitfalls.html#data-leakage).
They are implementation safeguards; actual field improvements remain to be measured.

### Validation, modified files and remaining status

- **PASSED:** 234 Flutter unit/widget/native-model regression tests, including
  preprocessing, acquisition routing, result UI, history/cloud and sensor guards.
  `flutter analyze --no-pub`: no issues. These apply to the repaired app; no app
  source changed during V4 notebook preparation, so they were not unnecessarily rerun.
- **PASSED:** 33 Python tests (17.129s), including original comparison/export
  safeguards, reference bundle verification, V4 path and original-artifact guards,
  config mismatch rejection, reviewed-label exclusions, mixed-label group isolation,
  insufficient-data rejection, immutable copied-image snapshots, metric gates,
  exact V4 loader parity on six fixtures, embedded normalization and inference-mode
  augmentation. Architecture testing used `weights=None`; no ImageNet download,
  checkpoint save, fitting, export or V4 accuracy evaluation was performed.
- **PASSED:** all 13 new notebook code cells compile; notebook has no execution
  outputs; preparation ZIP and contained source hashes match its pinned inventory.
- **PASSED:** all 46 original package/integrity/contract checks after preparation;
  `tools/verify_gills_v4_preparation.py` additionally verifies the unchanged original
  notebook, prepared bundle/source identity and absence of executed notebook cells.
  Evidence: `build/critical-ai/final-original-artifact-verification.json`.
- **PASSED:** Android APK built and installed preserving app data/sign-in;
  physical exact-image interpreter execution/parity verified. Final APK SHA-256
  `9407442ccecfdff9f21df7dec1426732e35025c9ba51c048ec1379a8bf209490`.
- **PRESERVED:** original Gills model SHA
  `dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e`,
  manifest SHA `e59bd95075b9cb14ec324f362974ef881ce99e1cf386846056be996d849ef100`,
  original notebook SHA above, original reports/hash inventory and backup files.
  Eyes/Scales active classification remains disabled,0.85 unchanged, official
  classification disabled for all models. No forced Fresh output was introduced.
- **NOT PERFORMED:** no new Firebase/Supabase record writes, production rule
  deployment, sensor changes, firmware flashing, Wi-Fi or calibration changes.
  Auto-save remained OFF for diagnostic repetitions; no diagnostic save was requested.

Changed files for this final continuation are the new V4 notebook and integrity
JSON; `tools/gills_v4_workflow.py`, `tools/prepare_gills_v4_notebook.py`,
`tools/test_gills_v4_workflow.py`, `tools/test_gills_v4_tensor_contract.py`,
`tools/verify_corrected_gills_android.py`, `tools/verify_gills_v4_preparation.py`;
the acceptance JSON/provenance copies;
and this report. The preceding section lists the app/native/build/test changes
that produced the repaired installed APK. Existing unrelated user changes were
not attributed to this work or reverted. Generated local deliverables/evidence
are under `build/critical-ai/`.

| Requested task | Status and practical limit |
| --- | --- |
| Task1: preprocessing correction | **PASSED**, exact Colab image and second real JPEG on physical Android; six independent software fixtures also pass |
| Task2: original training audit | **Local source/report audit completed**; actual full corpus/CSV/config audit and independent label verification **pending Drive execution/review** |
| Task3: Gills V4 plan/code | **PREPARED**, complete separate executable notebook, pinned helper bundle and locally tested guards; no training execution claimed |
| Task4: preserve existing implementation | **PRESERVED**; no model/threshold/mapping/official-activation changes, firmware or production deployments |
| Task5: final report | **UPDATED**, with actual outputs, confirmed/suspected findings, workflow and limitations |
| Earlier failed exact-input parity | **RESOLVED** by selecting/hash-verifying the correct image and correcting decoding/resize |
| Ground-truth diagnosis and new model metrics | **BLOCKED by missing independent freshness references and unreviewed Drive corpus**, not by interpreter execution |
| New V4 training | **NOT STARTED**; pending data readiness and explicit training approval |
| Physical ESP32 gills/save/storage/history acceptance | Remains a separate pending physical procedure; this result does not substitute for its actual capture/save checks |
