# Automatic ESP32 pH publishing continuation

Date: 2026-12-06, Asia/Manila. Baseline: the current workspace and the four
cloud-integration reports requested by the user, read before editing. This
continuation does not replace the earlier cloud implementation or its reports.
The repository still has no useful project commit baseline; BASELINE_SHA256.json
records 192 current-workspace files before this work. CHANGE_AUDIT.json records
the narrow continuation changes against those hashes.

## Result and actual causes

The existing sketch already sent eligible live samples directly over verified
HTTPS to `/telemetry/DEVICE_UID` every five seconds while armed. Wi-Fi loss
called `stopFish()`, clearing the live intent; authentication/reconnection could
not restore it. The Dashboard already subscribed through SensorMonitor and
WorkspaceData, but a listener error canceled every feed with no automatic retry.
Its stale indicators also used local time instead of the monitor's server offset.
The sketch omitted `stable=true` and `mode=FISH`, although the current source
rules already allow that pair and live measurement recording requires it.

The user's selected behavior is an explicit START command after verification;
FISH remains local-only and LIVE remains compatible. Changes are local only.

Local implementation/verification: PASSED. Analyzer is clean; 281 Flutter,
28 Chrome and 84 emulator tests pass (393 reported executions versus 368 before).
The C++ control test and final ESP32 compile pass. Physical/live-cloud acceptance
remains PENDING, with previous production blockers unchanged.

- START arms automatic latest-value publishing after saved calibration, both
  current-boot buffer verifications and valid device configuration. It clears
  the sample window, so buffers cannot supply a ready-to-publish fish reading.
- Wi-Fi loss retains armed fish intent, clears the token, any pending manual
  SAVE and the sample window. Reconnection/authentication and fresh stable
  samples permit publishing to resume. No offline sample backlog is replayed.
- STOP clears the mode, manual SAVE and sample window. No network/token callback
  arms a mode. Boot also starts idle, with fresh buffer checks required.
- FISH remains a verified local experiment; LIVE arms publishing from fish
  mode. SAVE still explicitly appends one eligible raw `/readings` entry.
  Automatic telemetry does not create history rows, confirmed measurements,
  visual inspections or Firestore documents.
- Diagnostics remain explicitly selected and write only `/sensor_tests`.
  Wi-Fi loss still disarms diagnostics, preserving their prior restart behavior.
- Fish telemetry and manual raw SAVE now include the optional explicit
  `stable=true`, `mode=FISH` evidence after the unchanged eligibility checks.
- SensorMonitor retries failed authorized feeds after 2, 4, 8, 16 and up to
  32 seconds. Same-role token refresh can repair denied subscriptions. Pausing
  app monitoring, losing authorization or disposing cancels recovery.
- Dashboard pH and status update on stream events; no refresh action is required.
  Staleness uses server-adjusted time. The existing layout/navigation remains.

## Control and safety contract

| State/action | Fish telemetry | Recovery |
|---|---|---|
| Boot, unverified calibration/buffers, STOP | Off | Network cannot arm it |
| Verified FISH | Local only | LIVE or START required for publishing |
| Verified START / FISH then LIVE | Eligible stable fish samples only | Auto resumes after transport recovery and fresh sampling |
| Unstable/invalid/stale/outside pH 4–7 | Off | Wait for eligible actual samples; no fabricated values |
| Diagnostic WATER/BUFFER4/BUFFER7 | `/sensor_tests` only | Explicit restart after Wi-Fi loss |
| App monitoring paused | App listeners off | No automatic listener restart; no device command sent |

STOP is processed before each new data request, including after an earlier
blocking request. The existing synchronous HTTPS operation can finish one
already-in-flight write before Serial STOP is processed. Its request cannot be
retracted. After STOP is acknowledged, reconnection does not schedule further
publishing. The last cloud record remains and becomes stale; the app cannot
infer physical STOP/power/connectivity without a device heartbeat.

GPIO34, LEDs 27/25/26, ADC conversion, sampling/trim/window sizes, stability
thresholds, buffer tolerance ±0.10, pH conversion, experimental classification,
pH 4–7 fish publishing domain, TLS roots, database host and authenticated UID
ownership are preserved. The 12-byte version-21 `aquasense/phcal21` NVS layout
and calibration read/write/reset functions are preserved. No physical NVS or
actual calibration values were read, reset, overwritten or independently tested.
No AI models, qualification flags, mappings or confidence thresholds changed.

The firmware example contained populated device settings and the sketch had no
local secrets.h. The settings were retained in Git-ignored secrets.h and the
example restored to placeholders. Their values are never included in this
report. Review/rotate previously shared device passwords separately before
deployment; no account credentials were changed by this continuation.

## Files in this continuation

- firmware/esp32_ph_sensor/esp32_ph_sensor.ino and new publishing_mode.h:
  operator mode, safe recovery, explicit fish evidence and STOP checks.
- firmware/esp32_ph_sensor/secrets.example.h: placeholders; ignored secrets.h
  retains the existing local settings and is not a distributable source file.
- lib/services/sensor_monitor.dart: bounded automatic subscription recovery.
- lib/screens/dashboard_screen.dart: server-adjusted stale indicators.
- lib/widgets/sensor_management_panel.dart: updated START/STOP instructions.
- test/sensor_monitor_test.dart: four new recovery/pause/revocation tests.
- test/dashboard_live_ph_test.dart: two new automatic display/time/isolation tests.
- test/firmware/: C++ control-state test target, including repeated reconnect
  after STOP, diagnostics and failed verification.
- tools/rules.test.mjs: one new real-emulator streaming/role/isolation test.

RTDB/Firestore/Storage rules, Supabase configuration/migrations/functions,
authentication provisioning, owner History/outbox/mirror services and AI assets
are not edited in this continuation. Live publishing uses existing source rules.

## Verification

Final executed results and the comparison with the 368 reported baseline are
in VERIFICATION_RESULTS.md. Source hashes and firmware artifact hashes are in
CHANGE_AUDIT.json and ARTIFACTS.json. Logs are in build/ph-live-*.log; do not
publish raw logs or firmware binaries with embedded device configuration.

Initial new Dashboard fixtures failed because one timestamp was in the future
and one assertion assumed a single badge instead of the two displayed badges.
The fixture and assertions were corrected without relaxing production validation.
An initial Arduino compile lacked ArduinoJson. The already-cached 7.4.3 archive
was extracted into workspace build dependencies; global libraries were untouched.
Those failed/intermediate runs are not reported as successful final verification.

## Previous blockers and deployment boundary

No production rules/functions/SQL deployment, physical upload, remote command,
hardware serial connection, flash erase, NVS reset, commit or push was performed.
Compile and emulator results do not establish live hardware/cloud operation.

Previous unresolved blockers remain: actual Supabase SQL/Storage authorization
execution and owner configuration/preflight; disabled stale-JWT revocation across
services; actual cross-device/private-preview/lifecycle acceptance; universal
Android native metadata locks; physical pH and camera acceptance. This task does
not rerun or claim resolution of those blockers. Earlier Web/APK artifacts remain
earlier build evidence; they are not rebuilt artifacts of this continuation.

Before any approved physical rollout, export/review the live RTDB rules and
confirm they allow the optional stable/mode pair. Preserve the current owner's
device claims/credentials, GPIOs and NVS partition. Compile-only instructions
are in VERIFICATION_RESULTS.md. Do not execute a hardware upload or production
deployment without separate explicit authorization.

After that authorization, an operator should inspect STATUS, preserve the
stored calibration, verify both buffers using stable samples, rinse/move to the
actual approved specimen, then START. Confirm genuine server timestamps and
changing pH in Dashboard; interrupt Wi-Fi and verify eligible fresh recovery.
Issue STOP, wait for its acknowledgement and the stale interval, reconnect and
verify the cloud timestamp remains unchanged until a new explicit start. Test
buffer diagnostics separately and confirm no fish/history contamination. Physical
tests, actual buffer results and actual publishing remain PENDING.
