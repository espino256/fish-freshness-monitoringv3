# AquaSense sensor management implementation and acceptance report

## Final continuation acceptance — 30 November 2026 (Asia/Manila)

This section supersedes the 29 November historical record below. Work resumed
from committed implementation `0756fa7fee9ee94ab39ebeb6439cb9750894389f`;
`git status --short`, `git diff --stat` and `git diff HEAD` initially returned
no changes. Both `database.rules.json` and
`firmware/esp32_ph_sensor/esp32_ph_sensor.ino` are tracked in that commit.
The commit contains 120 changed paths, including prior camera/AI work; the
13-file application summary was not the complete committed change list.
No implementation was reset or replaced.

### Required continuation tasks

| # | Task | Result | Actual evidence / limit |
| --- | --- | --- | --- |
| 1 | Read this report completely | PASSED | Read the complete original 346-line report, including physical acceptance and rollout gates. |
| 2 | Inspect Git status, diff, modified files | PASSED | Clean initial tree; reviewed commit summary, firmware comparison, structural rules differences and every continuation diff. |
| 3 | Verify firmware and rules modifications exist | PASSED | Both tracked at HEAD; source comparison and rules audit recorded in `build/sensor-resume-source-audit.log`. |
| 4 | Explicit fish evidence | PASSED | `writeMeasurement` sets `stable=true`, `mode=FISH` after `eligibleReading`; shared serialization covers latest telemetry and explicit raw `SAVE`. |
| 5 | Legacy five-field compatibility | PASSED | Old snapshots remain parsable/viewable; legacy writes remain accepted by rules; missing explicit evidence prevents Live recording. Flutter and emulator negative cases pass. |
| 6 | Preserve calibration, NVS, thresholds, buffers, diagnostics | PASSED | Nine firmware functions and every `constexpr` line match the saved supplied V3.1 sketch exactly. Version 21 / 12-byte `aquasense/phcal21` layout retained. Boot reads NVS only. |
| 7 | Final Flutter web build | PASSED | Configured release build exited 0; `build/web`, completed 30 November. |
| 8 | Launch configured app in Chrome | PASSED | Existing Supabase launcher; `http://localhost:57169`; user signed in personally. Startup reports Supabase configuration ready. |
| 9 | Management controls / responsive layouts | PASSED | Actual signed-in Chrome: connection probe, monitoring off/on, refresh, expanded details, instructions and diagnostics route. Settings/Diagnostics inspected at 320/390/768/1280 px. Device selection and permission gating also covered by isolated widget tests. |
| 10 | ESP32-CAM regression | PASSED | Firmware compile, native regression suite and final 44-test Chrome selection pass; actual camera route renders. Stream-first-frame, fallback, disconnect/refresh and authenticated/passwordless settings contracts are covered. Physical stream/capture remains BLOCKED pending an available board and camera authentication. |
| 11 | Diagnostics never enter fish history | PASSED | Separate parser/repository; no diagnostic save/mirror path. Emulator cross-path rejection and workspace isolation tests pass. Actual stale WATER snapshot appears only as diagnostics; fish reading/curve remains empty. |
| 12 | Reject stale, unstable, diagnostic, unverified Live inputs | PASSED | Recording tests reject missing/legacy evidence, instability, diagnostic mode, historical fallback, future/stale timestamps and disabled monitoring; checked again after asynchronous initialization. Firmware refuses publishing until both per-boot buffer verifications pass. |
| 13 | Database, cancellation, device status | PASSED | Actual authorized Chrome probe passed. Captured RTDB unsubscribe actions for `/readings`, `/telemetry`, `/sensor_tests`; resume/refresh restore feeds. Old data stays STALE; physical connection/calibration remain Unknown. |
| 14 | Exact production migration and firmware instructions | PASSED | Fresh production rules fetched read-only; exact six-addition patch, pinned candidate, backup and database-only rollout/rollback configs prepared. Deployment and upload remain PENDING approval. |
| 15 | Update final report | PASSED | Current results, command output, changed files, artifacts, rollout gates and physical procedure recorded here. |

### Corrections made in this continuation

- `FirebaseSensorSource.probe` used `.get()` for SDK-local
  `.info/serverTimeOffset`. The emulator reproduced `Invalid token in path`;
  the SDK metadata listener succeeds. The probe now uses `.onValue.first`,
  retaining server-offset time handling. The signed-in production probe now
  passes. This establishes the old call as a reproducible failure mechanism;
  no raw exception or token was exposed in the UI.
- Probe connection/offset timeouts now operate on streams so timeout errors
  cancel those temporary listeners. A late failed probe for a previously
  selected device can no longer overwrite the current device's status.
- PowerShell variable names are case-insensitive. `$flutterArgs = @()` was
  clearing the `$FlutterArgs` parameter, discarding options such as the web
  port. A separate `$launchArgs` accumulator preserves supplied options.
  A stubbed launcher check verified device, port, target and both Supabase
  define arguments without printing values.
- Added control, device-switch and SDK clock regression coverage. The existing
  camera stream tests now invoke browser-image callbacks on
  Chrome and fake service frames on native platforms; production camera code
  is unchanged.

### Actual validation output

Commands ran from the repository root unless `tools` is specified. Outputs
below are excerpts from saved logs, not previous reported results. Build
commands received the existing local Supabase client defines in memory;
their values are intentionally omitted.

```text
flutter analyze --no-pub
No issues found! (ran in 37.4s)

flutter test --no-pub --reporter expanded
01:07 +205: All tests passed!

# After the final camera test-only platform adaptation:
flutter test --no-pub --reporter expanded test/esp32_camera_stream_flow_test.dart
00:05 +3: All tests passed!

flutter test --no-pub --platform chrome --reporter expanded test/sensor_management_panel_test.dart test/sensor_monitor_test.dart test/ph_recording_test.dart test/sensor_diagnostics_screen_test.dart test/esp32_camera_service_test.dart test/esp32_camera_settings_test.dart test/esp32_camera_capture_flow_test.dart test/esp32_camera_stream_flow_test.dart
01:36 +44: All tests passed!

# tools: isolated demo emulators, including clock-metadata regression
firebase.cmd --config ../build/sensor-resume.firebase.json emulators:exec --only database,firestore,storage --project demo-aquasense "npm.cmd test"
# tests 48
# pass 48
# fail 0
Script exited successfully (code 0)

flutter build web --no-pub [existing Supabase client defines supplied]
Compiling lib\main.dart for the Web... 149.7s
√ Built build\web

flutter build apk --debug --no-pub [existing Supabase client defines supplied]
Running Gradle task 'assembleDebug'... 162.6s
√ Built build\app\outputs\flutter-apk\app-debug.apk

arduino-cli compile --fqbn esp32:esp32:esp32 --build-path build/validation/ph-sensor firmware/esp32_ph_sensor
Sketch uses 1062916 bytes (81%) of program storage space. Maximum is 1310720 bytes.
Global variables use 49128 bytes (14%) of dynamic memory, leaving 278552 bytes for local variables. Maximum is 327680 bytes.

arduino-cli compile --fqbn esp32:esp32:esp32cam --build-path build/validation/esp32-cam firmware/esp32_cam
Sketch uses 1051905 bytes (33%) of program storage space. Maximum is 3145728 bytes.
Global variables use 59752 bytes (18%) of dynamic memory, leaving 267928 bytes for local variables. Maximum is 327680 bytes.

Actual Chrome probe:
Application authentication and authorized database read passed.
STALE: Previous data is stale. STOP, idle, Wi-Fi loss and power loss cannot be distinguished without a device heartbeat.
Fish timestamp: Unavailable. Diagnostic timestamp: 2026-11-29 20:26:09.943.
Device heartbeat, Wi-Fi and device authentication: Unknown.

Actual RTDB WebSocket listener cancellation:
[{"action":"n","path":"/readings"},{"action":"n","path":"/telemetry"},{"action":"n","path":"/sensor_tests"}]

Actual Chrome responsive check:
Diagnostics rendered at 320/390/768/1280 px.
Settings rendered at 320/390/768/1280 px.
Observed layout/runtime errors: []
```

The emulator CLI required access to its installed config/cache outside the
workspace. Subsequent reruns encountered occupied ports left by emulator
shutdowns; unrelated processes were not terminated. The final successful run
used loopback ports 41251–41256, including an explicit Firestore WebSocket port,
in ignored `build/sensor-resume.firebase.json`, with identical local rule copies.
Node/Java deprecation and Storage shutdown warnings occurred after successful
tests; process exit was 0. The web build emitted a successful Wasm dry-run
advisory and font-tree-shaking messages. The APK used process-local
`_JAVA_OPTIONS=-Xmx2g`; repository Gradle settings were not changed.

An additional Chrome suite initially could not load CanvasKit because the local
Flutter test server returned errors for `/canvaskit/chromium/*`. Its Windows
handler compares a filesystem-converted path to a forward-slash prefix.
The isolated runner was supplied the unchanged CanvasKit files from `build/web`
using a temporary Playwright route, then its test iframe was reloaded. This
workaround changes neither application code nor test assertions. That first
run reached 42 passing tests and exposed two native-frame-only test assumptions.
Those test inputs were corrected without changing their assertions or production
camera code. The final run passed all 44 tests, exited 0, and skipped none.
Its asset workaround is retained in
`build/sensor-resume-canvaskit-workaround.cjs`; run it with the isolated test
Chrome's debugging port after the runner starts. Final evidence is in
`build/sensor-resume-chrome-tests-final.log` and
`build/sensor-resume-canvaskit-workaround-final.log`. The CanvasKit test-server
issue remains a local Flutter tooling limitation; the built application serves
its CanvasKit resources normally. Browser camera tests exercise mocked image
callbacks and captures, not a real LAN camera or real MJPEG decoding.

### Actual browser evidence and limits

The authenticated app read an existing WATER diagnostic captured on
29 November at 20:26:09.943 Asia/Manila: pH 6.937, approximately 1547.6 mV,
ADC 1712.3. This is an old database snapshot, **not a new physical reading**.
Settings labels it stale; Diagnostics clears its live gauge and labels the
previous snapshot. There is no current fish snapshot. The Live recording
dialog shows `No eligible stable fish reading available`; no Fish / Session ID
or pH was entered and no measurement/inspection was saved during acceptance.

Buffer verification is enforced in the authenticated firmware publishing
contract. The wire record has no separate `verified7`/`verified4` fields;
the app does not claim to independently observe current physical calibration.
Legacy snapshots without explicit fish/stability evidence are ineligible.
All synthetic fixtures used for automated validation stayed in local tests or
the `demo-aquasense` emulator; none were injected into production telemetry.

### Files and artifacts

Continuation files changed:

- `lib/services/sensor_monitor.dart` — probe metadata, timeout cancellation,
  selected-device error isolation.
- `scripts/run-aquasense.ps1` — preserve Flutter arguments.
- `test/sensor_monitor_test.dart`, `test/sensor_management_panel_test.dart` —
  additional regression/control checks.
- `test/esp32_camera_stream_flow_test.dart` — platform-correct test event input.
- `tools/rules.test.mjs` — SDK-local metadata regression.
- `docs/migrations/sensor-management-rtdb-20261130.patch.json` — exact six
  additions against the freshly fetched production rules; RFC 6902 review
  artifact, **not** a Firebase rules deployment file.
- `docs/SENSOR_MANAGEMENT_REPORT.md` — this final continuation record.

Existing `database.rules.json`, both firmware sketches, AI models and Colab
datasets were not modified. `git diff --exit-code HEAD -- assets/models ai colab
datasets '*.ipynb'` returned 0. Credentials and local secret files were not
printed or edited. No flash/NVS operation, recalibration, buffer bypass,
FISH/LIVE/SAVE command or production rule deployment was performed.

Artifacts retained locally:

| Artifact | Location / verification |
| --- | --- |
| Release web bundle | `build/web/`; `main.dart.js` 4,082,727 bytes; SHA-256 `9511ed4534c5ff8c75870fde8e2869484f15e039607267e98965020ca2f183fc` |
| Updated debug APK | `build/app/outputs/flutter-apk/app-debug.apk`; 267,605,082 bytes; SHA-256 `b06a9f7c5076226969a8b2a3619b6ab84a4c66d3e36d6d08f04ba59b2c420ccd` |
| Firmware compile output | `build/validation/ph-sensor/`, `build/validation/esp32-cam/`; local binaries may contain device credentials and must remain private |
| Fresh production rules backup | `build/sensor-resume-production-rules.json`; HTTP 200, read-only fetch |
| Pinned deployment and rollback bundle | `build/validation/sensor-rollout/{firebase.json,database.rules.json,production-before.rules.json,rollback.json}` |
| Audit and command logs | `build/sensor-resume-*.log` |
| Listener evidence | `build/sensor-resume-listener-actions.json` |
| Browser screenshots | `build/sensor-resume-{settings,diagnostics}-{320,390,768,1280}.png`, `build/sensor-resume-settings.png` (successful probe), `build/sensor-resume-monitoring-paused.png`, `build/sensor-resume-monitoring-resumed.png`, `build/sensor-resume-live-record-ineligible.png`, `build/sensor-resume-camera.png` |

### Exact rules migration — prepared; deployment PENDING explicit approval

The fresh production fetch succeeded at 10:37 Asia/Manila on 30 November:

```powershell
firebase.cmd database:get /.settings/rules --project fish-freshness-monitor --instance fish-freshness-monitor-default-rtdb --output build/sensor-resume-production-rules.json
```

Production already contains the reviewed `/sensor_tests` branch. Compared with
that fresh backup, the candidate adds exactly these six branches, with no
replacement or removal of prior rule values:

```text
/rules/telemetry/$uid/stable
/rules/telemetry/$uid/mode
/rules/readings/$id/stable
/rules/readings/$id/mode
/rules/measurement_history/$id/deviceId
/rules/measurement_history/$id/capturedAt
```

The mode/stability fields are optional for legacy records, but when present
must be paired with `stable=true`, `mode=FISH`. Provenance fields must be paired;
capture time must be positive and at most five seconds ahead of server time.
Ownership, role restrictions, immutable history and default-deny remain intact.
Replaying the six-operation patch against the fresh backup reproduced the
candidate exactly. The deployment config was checked to contain only Database
configuration with the exact target instance.

Pinned candidate SHA-256:
`0116691736deb2d93af1a0db7c583e7819e172b2c9d9fbee3bff650f400d8f4a`.
Fresh production backup SHA-256:
`452bad5f761e2a2c394791d5bffe3e7e62162d566aaf7eea3a4bab840766a7ff`.

Before deployment, repeat the read into a **new** file and compare parsed JSON
against `build/validation/sensor-rollout/production-before.rules.json`. Stop if
production drifted; review/rebase the migration and rerun emulators. Verify the
candidate hash, authorized Firebase account/project, target instance, and the
six-addition patch; preserve the fresh backup outside transient build cleanup.
No credentials or command-line access tokens are needed in these commands.

Only after explicit deployment approval, from the repository root:

```powershell
firebase.cmd database:get /.settings/rules --project fish-freshness-monitor --instance fish-freshness-monitor-default-rtdb --output build/validation/sensor-rollout/production-preflight.rules.json
node -e "const fs=require('fs'),a=require('assert/strict'); a.deepEqual(JSON.parse(fs.readFileSync(process.argv[1],'utf8')),JSON.parse(fs.readFileSync(process.argv[2],'utf8'))); console.log('Production preflight PASSED');" build/validation/sensor-rollout/production-preflight.rules.json build/validation/sensor-rollout/production-before.rules.json
# Stop on any failed command; review production drift before proceeding.
Get-FileHash build/validation/sensor-rollout/database.rules.json -Algorithm SHA256
firebase.cmd deploy --only database --project fish-freshness-monitor --config build/validation/sensor-rollout/firebase.json
firebase.cmd database:get /.settings/rules --project fish-freshness-monitor --instance fish-freshness-monitor-default-rtdb --output build/validation/sensor-rollout/production-after.rules.json
node -e "const fs=require('fs'),a=require('assert/strict'); a.deepEqual(JSON.parse(fs.readFileSync(process.argv[1],'utf8')),JSON.parse(fs.readFileSync(process.argv[2],'utf8'))); console.log('Deployed rules verified');" build/validation/sensor-rollout/production-after.rules.json build/validation/sensor-rollout/database.rules.json
# Repeat the app read-only probe after deployed JSON matches the candidate.
```

The prepared deployment config names the exact instance and only Database
rules. Rollback, only if separately approved and needed after drift review:

```powershell
firebase.cmd deploy --only database --project fish-freshness-monitor --config build/validation/sensor-rollout/rollback.json
```

Rollback restores the fresh current production baseline **including diagnostics**.
Do not use the older 29 November backup, which lacks `/sensor_tests`, for this
rollout. Rollback does not delete records; disarm updated firmware through an
authorized operator before restoring rules that reject its added fish fields.

### Firmware rollout and physical acceptance — PENDING / BLOCKED

Firmware upload is PENDING separate explicit approval. Physical acceptance is
BLOCKED until actual hardware, fresh passing buffers, and the authorized
operator are available. The previous report's failing buffer values remain
historical evidence; they were not remeasured or overridden here.

1. Approve and verify rules first. Confirm the actual board, COM port, core,
   existing partition configuration, and erase setting; retain NVS. Current
   compile target is `esp32:esp32:esp32`, Arduino-ESP32 3.3.12 / ArduinoJson 7.4.3.
   Recheck these before upload; do not infer the installed board configuration
   from compile success.
2. Retain the ignored local `secrets.h`. Close competing Serial monitors. After
   **separate upload approval**, compile/upload the canonical pH sketch using
   the verified board/port; do not pass erase flags or change partitions:

   ```powershell
   $arduino = 'C:\Program Files\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe'
   & $arduino compile --fqbn esp32:esp32:esp32 --build-path build/validation/ph-sensor firmware/esp32_ph_sensor
   & $arduino upload --fqbn esp32:esp32:esp32 --port <verified-COM-port> --input-dir build/validation/ph-sensor firmware/esp32_ph_sensor
   ```

3. At Serial 115200/New Line, an authorized operator uses `STOP`, `STATUS`;
   confirm recovered `aquasense/phcal21` version 21 / 12-byte calibration.
   Reference saved values are 1536.52 mV (pH7) and 2064.78 mV (pH4), never values
   to write automatically. Do not issue `CAL7`, `CAL4`, `RESET` or flash erase.
4. Rinse between fresh buffers, use `NEW`, wait for the unchanged stable window,
   run `VERIFY7` and `VERIFY4`. Both must pass within ±0.10 pH in the current
   boot. On failure stop; obtain a separate decision about probe/buffer service
   or recalibration. Never bypass verification.
5. With authorization for physical diagnostics, use `TESTWATER`/`TESTBUFFER7`/
   `TESTBUFFER4` in matching liquids. Compare real Serial HTTP 200/204, UID,
   timestamp, pH, ADC and voltage with Settings/Diagnostics. `STOP`; wait 30 s
   and verify STALE/cleared gauge. Check that fish history/analytics stay free
   of diagnostics. No fake records or inferred freshness results are acceptable.
6. FISH/LIVE activation requires **separate explicit authorization for an actual
   fish experiment**, both buffer passes, actual fish/probe/session identity,
   reviewed rules and flashed firmware. Only then may an operator use `FISH`,
   `LIVE`, compare real `stable=true`/`mode=FISH` telemetry and explicitly save a
   legitimate measurement. Never run these commands in water/buffers. Verify
   duplicate/stale/unstable rejection and `STOP` behavior.
7. Physical ESP32-CAM acceptance requires its real board, LAN access and camera
   password supplied in the app. Test secured/standard mode as configured,
   connection, first frame, stream failure/snapshot fallback, capture and
   disconnect cleanup on Android/web. Do not save a fabricated inspection.
   No camera firmware upload is needed for this continuation.

There is no firmware heartbeat reporting STOP/power/network/calibration state;
Unknown remains the correct physical status where evidence is missing. Existing
experimental freshness limits, AI class-mapping restrictions and scientific
validation requirements remain unchanged.

### Remaining release gates

| Gate | Result | Requirement |
| --- | --- | --- |
| Remaining local software verification | PASSED | No unresolved application test, analyzer, build or compile failures. The optional Chrome test runner needs the documented CanvasKit asset workaround on this machine. |
| Production rules deployment | PENDING | Fresh drift preflight, reviewed candidate/backup and explicit deployment approval. Diagnostics rules already exist; the six fish/provenance additions are not deployed. |
| Updated pH firmware flashing | PENDING | Separate explicit upload approval, verified board/COM/partition/erase configuration, protected local credentials and NVS retention. |
| Physical buffer/diagnostic/fish acceptance | BLOCKED | Actual hardware and fresh passing per-boot buffer checks. No current physical verification was performed; FISH/LIVE require separate authorization. |
| Physical ESP32-CAM acceptance | BLOCKED | Actual camera, LAN reachability and camera credentials entered privately by the operator. |

No release gate was treated as approved by elapsed time or compile/test success.

## Historical implementation record — 29 November 2026

The remainder preserves the prior handoff verbatim. Its earlier live-probe,
deployment-baseline and final-build statuses are superseded by the current
continuation results above.

Date: 29 November 2026 (Asia/Manila).

The application now distinguishes fish telemetry, diagnostic activity, stale data,
application database connectivity, and unknown physical device connectivity.
Local software verification is recorded below. The live feed probe failed;
production rule deployment and firmware flashing remain pending. The latest
recorded buffer verification did not pass, so physical live acceptance is blocked
pending successful buffer checks.

## Root cause and architecture audit — PASSED

The previous Settings device row read only `WorkspaceData.latest`, sourced from
`/telemetry` with a `/readings` fallback. V3.1 `TESTWATER`, `TESTBUFFER7` and
`TESTBUFFER4` write only `/sensor_tests/{device UID}`. Those successful diagnostics
therefore could not populate the fish-only Settings row. V3.1 starts with cloud
publishing disarmed; `FISH` enables local experimental fish mode, and a separate
`LIVE` command arms eligible fish telemetry. `SAVE` appends one eligible raw fish
record to `/readings`. `STOP` disarms publishing and leaves existing cloud values.

Settings previously interpreted a fish reading older than 20 seconds as
**Offline**. The workspace header also interpreted missing fish telemetry as
**ESP32 Offline**. Neither establishes a physical disconnection: this firmware
has no cloud heartbeat or reported STOP/idle status. The old monitoring preference
hid UI values while the underlying subscriptions continued.

These causes are established from the repository. The currently connected board's
power, mode, Wi-Fi, credentials and deployed production rules were not inspected
through a live authenticated session during this work; their current condition
cannot be inferred from the old indicator.

| Path | Purpose and resulting behavior |
| --- | --- |
| `/telemetry` | Latest actual fish snapshot per authenticated device UID. |
| `/readings` | Existing append-only raw fish records, including firmware `SAVE`. |
| `/sensor_tests` | Water/buffer diagnostics; separate parser, 30-second stale threshold, no fish classification or history writes. |
| `/measurement_history` | Explicitly confirmed fish/session measurements; manual or eligible Live ESP32. |
| `/visual_inspections` | Visual inspection records; existing matching fish/session association retained. |
| `/analyses` | Existing analysis results; no diagnostic ingestion. |

Inspected application files: `lib/screens/{app_shell,settings_screen,dashboard_screen,
camera_screen,history_screen,ph_measurement_screen,sensor_diagnostics_screen}.dart`,
`lib/widgets/{record_ph_dialog,live_ph_card,aqua_ui}.dart`,
`lib/services/{firebase_service,monitoring_repository,workspace_data,
sensor_diagnostics_controller,sensor_diagnostics_repository,
ph_measurement_history_service,cloud_history_service,firestore_sync_service,
freshness_interpreter,auth_session_controller,local_history_store,demo_session}.dart`,
`lib/models/{telemetry,sensor_diagnostic,ph_measurement,inspection_entry}.dart`,
`lib/core/{app_preferences,app_info}.dart`, and relevant existing tests.

Inspected configuration and hardware files: `database.rules.json`,
`firestore.rules`, `firebase.rules-test.json`, `tools/package.json`,
`tools/rules.test.mjs`, `firmware/esp32_ph_sensor/esp32_ph_sensor.ino`,
`docs/AQUASENSE_V31_AUDIT.md`, `docs/AQUASENSE_V31_ACCEPTANCE.md`, and the hardware
documentation. Local `secrets.h` contents were not printed or copied.

## Task results

| Task | Result | Evidence and limits |
| --- | --- | --- |
| 1. Audit architecture | PASSED | Code paths, firmware command semantics, rule authorization and misleading indicators traced above. Current physical state remains unverified. |
| 2. Sensor Settings panel | PASSED | Responsive teal/aquatic panel; separate fish and diagnostic values; expandable device details; no invented firmware, calibration or network success. |
| 3. Functional controls | PASSED | Controls and subscription cancellation are covered by automated tests. The live Chrome toggle was not changed because user activity interrupted the interaction. |
| 4. Evidence-based status | PASSED | ONLINE, DIAGNOSTIC ACTIVE, STALE, NO DATA, UNKNOWN and ERROR tested. STANDBY/OFFLINE reserved for explicit device evidence, unavailable in current firmware. |
| 5. Connection test | FAILED (live probe) | The implementation and automated coverage pass, but the actual Chrome probe returned “Sensor feed could not be read. Check application authentication and network, then refresh.” Root cause is undetermined; physical ESP32 connectivity remains Unknown. |
| 6. Dashboard and recording | PASSED | Shared selected device and status, actual fish curve/analytics, live eligibility guards, manual entry, provenance and duplicate protection tested locally. Physical cloud acceptance is PENDING. |
| 7. Firmware safety | PASSED | Compile-only verification passed. Added capture evidence only; no flash, calibration writes, remote commands or mode activation performed. |
| 8. Existing successful behavior | PASSED | Existing diagnostics and ESP32-CAM automated regressions pass. Historical physical evidence is retained as user-reported evidence only. |
| 9. Automated validation/builds | PASSED | Flutter analysis, 202 Flutter tests, 47 emulator tests and final web build passed. Firmware compilation results are recorded below. |
| 10. Completion report | PASSED | This report includes scope, evidence, rollout requirements and exact acceptance steps. |

## Functions and UI — PASSED

`SensorMonitor` observes authentication claims, application database connection,
server time offset, fish telemetry and permitted diagnostic snapshots. It owns
subscription cancellation, authorization changes, device selection, timestamp
freshness and a bounded read-only connection probe. Delayed probes are invalidated
when monitoring, account, or device selection changes. Errors shown to the user
are sanitized.

Settings shows device identity, documented project GPIO34/ADC1 wiring, firmware
Unknown, application authentication and database connection, device Wi-Fi/auth
Unknown, current hardware mode/publishing Unknown, separate fish and diagnostic
pH, capture voltage/ADC/stability, both timestamps and calibration/verification
Unknown. A previous snapshot is explicitly marked stale. Hardware specifications
are labeled as project wiring rather than claimed live device metadata.

The monitoring switch cancels live/diagnostic/connection/offset subscriptions and
the raw readings subscription. Authentication remains observed so role changes
can clear access. Confirmed measurement/inspection history remains independent.
Re-enabling or refreshing resubscribes; an old snapshot keeps its old timestamp.
The app sends no power or firmware control command. Sensor Diagnostics is an
independently authorized read-only route and requires monitoring to be enabled
when opened from Settings or the workspace header.

The dashboard and header use the shared sensor status. The fish curve merges
persisted `/readings` with up to 1,000 actual fish telemetry snapshots observed
during this application session, deduplicated by device and timestamp. These
session observations do not create backend records. Selecting another device
filters fish history and clears eligibility for the previous device.

Live recording requires a valid Fish / Session ID, a selected current live fish
snapshot, explicit `mode=FISH`, explicit `stable=true`, and a timestamp within the
existing 20-second fish freshness window. The state must be ONLINE. Diagnostics,
historical-only fallback, unknown stability, stale/unstable data, disabled
monitoring and invalid data are rejected. Eligibility is checked again after
awaiting local history initialization. The open dialog follows feed changes.

Manual entry accepts a finite independently measured pH in 0–14. The identifier
uses the visual inspection format: 1–100 letters, numbers, spaces, underscores,
dots or hyphens, with surrounding whitespace removed. Existing confirmed history
association matches `fishOrSessionId` against the visual inspection's `sessionId`.
No automatic cross-fish association was introduced.

Both modes retain source and save timestamp. Live records additionally retain
`deviceId` and `capturedAt`, including local persistence; the Firestore mirror uses
the actual capture time as `measuredAt`, with legacy save timestamps as fallback.
In-flight submission guards and session/persisted provenance checks prevent
accidental repeated saves. A live cloud record uses a deterministic SHA-256 ID
derived from account, fish ID, device and capture timestamp. A rejected retry is
accepted as already saved only after confirming matching immutable ownership and
provenance. The existing explicit local fallback and Firestore retry behavior
remain available. Manual repeat measurements remain possible after completion.

## Proposed firmware and database changes — PASSED locally, PENDING deployment

The current five-field fish telemetry has no explicit stability or medium/mode
evidence. Legacy fish snapshots remain viewable but cannot qualify for Live ESP32
recording. This avoids assuming successful calibration or stability from a
numeric pH alone.

The proposed firmware adds `stable=true` and `mode=FISH` inside
`writeMeasurement`, after its existing `eligibleReading` guard. The same evidence
is included in explicit raw history `SAVE` records. The function still requires
the existing fish/live flags, NVS calibration, both buffer verifications, valid
voltage/ADC, unchanged stability thresholds, timestamp recency, valid token,
Wi-Fi and clock. Its experimental pH 4–7 publishing restriction is unchanged.

The RTDB rule additions permit the optional pair `stable=true`, `mode=FISH` in
fish paths while preserving legacy records. Each field requires the other.
Diagnostic media/mode remain rejected in fish paths, and fish mode remains
rejected in `/sensor_tests`. Confirmed history optionally accepts paired
`deviceId` and `capturedAt`; capture time must be positive and no more than five
seconds ahead of server time. Existing device UID ownership, human role checks,
immutable records and default-deny access are preserved.

No heartbeat channel was added. Explicit idle, STOP, device Wi-Fi, device auth,
firmware version and calibration status remain Serial-only. In particular,
STOP followed by a stale snapshot is not proof of STANDBY or OFFLINE. A future
heartbeat would require its own secured contract and deployment review.

`STATUS`, `VERIFY7`, `VERIFY4`, `TESTWATER`, `TESTBUFFER7`, `TESTBUFFER4`, `STOP`,
`FISH`, `LIVE`, `SAVE`, saved NVS layout and all thresholds are preserved. The
ESP32-CAM firmware was not changed by this task.

## Security and Firebase verification

- PASSED: 47 emulator tests across RTDB, Firestore, Storage and existing backend
  utilities, including unauthorized users, device/human role separation,
  conflicting role claims, UID ownership, diagnostic isolation, immutable
  provenance and rejection of invalid evidence.
- PASSED: new monitor source exposes only read operations; no unauthenticated
  commands, refresh tokens, passwords or service account contents are exposed.
- PASSED: diagnostics require verified inspector/admin claims; consumer/vendor
  accounts subscribe only to fish data. Role revocation clears monitor data.
- PENDING: authenticated acceptance against the deployed production rules and
  actual hardware. Emulator fixtures establish authorization behavior, not
  physical measurements or deployed-cloud success.

The existing emulator ports were occupied. `firebase.sensor-test.json` now
provides separate loopback-only ports 40151–40155 and uses the same repository
rules. Ports 39851 and 39852 were occupied; replacement ports were selected
after checking availability. Tests used project `demo-aquasense`; no production
deployment was performed in this continuation.

The two saved production-rule backups
(`backups/firebase-rules/database.rules.json` and
`backups/firebase-rules/production-rtdb-rules-20261129-1405.json`) were parsed
and found structurally identical. The local proposed rules differ only by added
branches at `/rules/sensor_tests`, `/rules/telemetry/$uid/stable`,
`/rules/telemetry/$uid/mode`, `/rules/readings/$id/stable`,
`/rules/readings/$id/mode`, `/rules/measurement_history/$id/deviceId`, and
`/rules/measurement_history/$id/capturedAt`; no prior rule values were removed
or changed. A fresh production fetch and deployment preflight are still required
before any future deployment.

## Validation results

| Check | Status | Observed result |
| --- | --- | --- |
| `flutter pub get` | PASSED | Dependencies resolved without upgrading constraints. |
| Final `flutter analyze` | PASSED | No issues found. |
| Final `flutter test` | PASSED | 202 tests passed, including ESP32-CAM regressions and responsive layouts. |
| Firebase emulator authorization suite | PASSED | 47 tests passed, zero failed, skipped or todo. Runtime emitted Java deprecation/shutdown warnings; command exit code 0. |
| Final `flutter build web --no-pub` | PASSED | Final build generated the production web output in `build/web`. |
| Final `flutter build apk --debug --no-pub` | PASSED | Final APK generated; a transient JNI metadata file lock recovered on retry. Java heap set to 2 GB. |
| ESP32 compile only | PASSED | Arduino CLI 1.5.1: pH sensor `esp32:esp32:esp32` used 1,062,916/1,310,720 bytes (81%) and 49,128/327,680 bytes RAM (14%); ESP32-CAM `esp32:esp32:esp32cam` used 1,051,905/3,145,728 bytes (33%) and 59,752/327,680 bytes RAM (18%). Compile only; neither board was flashed. |
| Configured launcher web startup | PASSED | `scripts/run-aquasense.ps1` served the app on Flutter's web-server device at `http://localhost:57169`; HTTP 200. No `.env` values were read or printed. |
| Configured Chrome launch | BLOCKED | The configured launcher served the app over HTTP, but was not opened in the active Chrome session to avoid disrupting user interaction. |
| Chrome live database probe | FAILED | The app rendered in Chrome, but the read-only sensor-feed probe returned the sanitized error above. The direct Chrome launch also reported missing Supabase defines because it bypassed the launcher; the launcher-based HTTP response does not establish database connectivity. The monitoring toggle was left unchanged. |
| Production deployment / firmware flash | PENDING | Requires fresh preflight and separate explicit approval; neither performed. |
| Physical hardware acceptance | BLOCKED | Latest recorded buffer checks were pH 7 = 7.172 and pH 4 = 4.231, so do not proceed to water/live acceptance. Saved calibration values remain 1536.52 mV (pH 7) and 2064.78 mV (pH 4); no recalibration or hardware action was performed in this continuation. |

Flutter logs are under `build/sensor-management-*.log`. Compile output is under
`build/validation/ph-sensor` and `build/validation/esp32-cam`; firmware binaries
can contain local device credentials and are not public delivery artifacts.

## Files changed by this task

Functional application changes:

- `lib/services/sensor_monitor.dart` (new).
- `lib/widgets/sensor_management_panel.dart` (new).
- `lib/models/telemetry.dart`, `lib/models/ph_measurement.dart`.
- `lib/services/workspace_data.dart`,
  `lib/services/ph_measurement_history_service.dart`,
  `lib/services/firestore_sync_service.dart`.
- `lib/screens/app_shell.dart`, `lib/screens/settings_screen.dart`,
  `lib/screens/dashboard_screen.dart`, `lib/widgets/record_ph_dialog.dart`.
- `database.rules.json`, `firmware/esp32_ph_sensor/esp32_ph_sensor.ino`.

Validation and documentation changes:

- `test/support/fake_sensor_source.dart`, `test/sensor_monitor_test.dart`,
  `test/ph_recording_test.dart`, `test/sensor_management_panel_test.dart` (new).
- `tools/rules.test.mjs`, `firebase.sensor-test.json` (new isolated config).
- `docs/SENSOR_MANAGEMENT_REPORT.md` (this report).
- Formatter-only adjustments in existing
  `test/esp32_camera_stream_flow_test.dart` and
  `test/firestore_sync_coordinator_test.dart`.

The workspace already contained extensive application, firmware, rules and
documentation edits before this task. Those pre-existing changes were preserved;
the repository's complete diff against HEAD is not the change list for this task.

Continuation changes:

- `firebase.sensor-test.json`: moved isolated emulator ports from 39851–39855 to
  40151–40155 after detecting conflicts on the previous range.
- `docs/SENSOR_MANAGEMENT_REPORT.md`: recorded final local validation, live probe
  failure, physical buffer blocker and rollout gates.
- No dependency manifests, production rules, application source, firmware source,
  private secrets or hardware state were changed in this continuation.
- `android/java_pid48228.hprof` remains untracked; it was not read or modified.
  Keep it out of commits because heap dumps can contain process memory.

## Exact application and hardware acceptance steps — PENDING physical execution

1. Install the generated `build/app/outputs/flutter-apk/app-debug.apk` on the test
   Android device, or serve `build/web` through the existing approved hosting
   workflow. Sign in with a verified inspector/admin account for diagnostics.
   Consumer/vendor accounts can view fish telemetry but cannot view diagnostics.
2. Open **Settings → Devices & Sensors**. Enable **Application sensor monitoring**.
   Select the actual authorized UID if multiple devices are listed. Open
   **Device details & diagnostics** to inspect raw capture and connection evidence.
   Missing evidence must read Unknown/Unavailable.
3. Press **Test sensor connection**. Record the database read result, selected
   UID, separate fish/diagnostic timestamps and freshness state. A successful
   database read alone does not prove the ESP32 is physically connected.
4. On the existing V3.1 board, open Serial at 115200 baud with New Line. Use
   `STOP`, then `STATUS`. Confirm the existing calibration is recovered. Do not
   run `CAL7`, `CAL4` or `RESET` for this acceptance procedure. Use `AUTH` only if
   authentication is needed; it disarms publishing.
5. Using real fresh buffers, rinse between liquids, use `NEW`, wait for the
   unchanged stable window and complete `VERIFY7` and `VERIFY4`. Record actual
   results. Do not replace them with the historical user-reported pH7=7.092 and
   pH4=4.090 passes. Those values and the previous HTTP 204/Android/STOP/stale
   passes are historical evidence only.
6. With the probe in water, run `TESTWATER` after the required verification and
   authentication. Confirm an actual successful HTTP response and
   **DIAGNOSTIC ACTIVE** in Settings. Compare real pH, voltage, ADC, UID and
   timestamp with **Sensor Diagnostics**. Repeat with `TESTBUFFER7`/`TESTBUFFER4`
   and the matching liquid/filter if required. Fish cards/history must not
   receive those diagnostic values.
7. Run `STOP`; allow an already-running synchronous request to finish. At 30
   seconds from the final diagnostic timestamp, confirm **STALE** and that the
   Diagnostics live gauge clears. Check app-network disconnection separately:
   the application database connection should change, with physical ESP32
   connectivity still Unknown.
8. Disable application monitoring. Confirm values clear and the UI explains that
   hardware remains powered. Re-enable and refresh; old data must remain stale.
   Test selection of a second real UID if available. Revoke the test account's
   diagnostics permission and refresh its token; diagnostic access must clear.
9. Record a real independently measured value through **Record pH measurement →
   Manual entry**, using an actual Fish / Session ID. Check history source,
   timestamp, local/cloud outcome and the same identifier in a visual inspection.
   Test blank/invalid IDs, invalid pH and rapid repeat taps.
10. Live recording needs separately approved deployment of the reviewed RTDB
    rules and separately approved flashing of the reviewed sketch. Deploy rules
    before a new sketch attempts the added fields. The app and existing
    diagnostics can be exercised before these approvals, but legacy fish
    snapshots cannot pass the new live stability guard.
11. Only after explicit authorization for an actual fish experiment, with both
    buffer verifications passed and the probe on that actual fish, use `FISH`
    (local experimental mode), then `LIVE` (cloud publishing). Never use these
    commands with water/buffers. Confirm real stable fish telemetry carries
    `stable=true` and `mode=FISH`, compare dashboard timestamp/pH/curve, then
    record it against the actual Fish / Session ID. Verify repeat recording of
    the same capture/session is rejected; STOP/stale/unstable data cannot save.
12. Re-run the existing ESP32-CAM connection, stream, capture and inspection
    workflow on Android/web. Record physical outcomes and timestamps. The
    automated camera regression suite does not establish LAN/hardware success.

## Production and firmware rollout — PENDING

No production rules deployment or firmware upload was performed. Before a future
rules deployment, retrieve the latest rules for project
`fish-freshness-monitor` and database instance
`fish-freshness-monitor-default-rtdb`, compare them against the verified saved
backup, and confirm the seven additions above are still the only diff. Obtain
fresh explicit approval, then run from the repository root:

```powershell
firebase deploy --only database --project fish-freshness-monitor
```

`firebase.json` maps the database deployment to `database.rules.json`. Verify the
deployment and deployed rules before any firmware that publishes the added
fields is considered ready.

Firmware was compile-tested only. Following separate explicit upload approval,
re-detect the connected board and COM port, then use the local ignored
`secrets.h` with the ordinary Arduino CLI upload flow:

```powershell
$arduino = 'C:\Program Files\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe'
& $arduino compile --fqbn esp32:esp32:esp32 .\firmware\esp32_ph_sensor
& $arduino upload --fqbn esp32:esp32:esp32 --port <verified-COM-port> .\firmware\esp32_ph_sensor
```

Do not pass erase options or change the partition layout. After an approved
upload, verify `aquasense/phcal21`, calibration values, Wi-Fi and Firebase auth
at Serial 115200 baud. Keep cloud publishing off until fresh `VERIFY7` and
`VERIFY4` checks pass; do not activate `FISH` or `LIVE` for this sensor-management
acceptance task.

To reproduce local authorization tests from the project root:

```powershell
Set-Location tools
firebase.cmd --config ../firebase.sensor-test.json emulators:exec --only database,firestore,storage --project demo-aquasense "npm.cmd test"
```

These acceptance checks do not validate scientific fish freshness accuracy or
food safety. Existing V3.1 experimental restrictions remain in force.
