# AquaSense V3.1 integration audit — 2026-11-29

Audit performed before implementation. The workspace already contains extensive
uncommitted camera, Firestore, history, security and UI changes. They are user
work and must not be reset. Pre-change copies of the existing files touched by
this task are in ignored `build/aquasense-v31-before/`.

| Area | Finding / compatibility |
| --- | --- |
| Identity | Firebase SDK session; `app_role` takes precedence over legacy `role`. Supabase uses `role=authenticated`; device claims must never receive human access. Existing shell role refresh is not a sufficient diagnostics authorization boundary. |
| Initialization | `main.dart` and `FirebaseService` initialize the default project using generated options. No new project/configuration needed. |
| RTDB | Default deny. Device-owned `telemetry`, append-only `readings`, verified human reads; confirmed `measurement_history` separate. No diagnostics path exists. Existing sensor voltage unit is **volts**, including rules; diagnostics will retain volts on wire and convert to mV for display. |
| Monitoring / analytics | `MonitoringRepository` feeds `WorkspaceData`, dashboard and history; pH threshold helpers currently classify fish telemetry. Diagnostics must not use these helpers or enter this repository. |
| Confirmed history | `PhMeasurementHistoryService` writes explicit fish/session associations, then mirrors confirmed records. Diagnostics must have no save or mirror operation. |
| Camera / AI | Existing ESP32 camera capture/stream and manual gills/eyes/scales selection. Bundled model output mapping is unverified, and experimental inference remains inconclusive. Preserve these restrictions and tests. |
| Supabase | Private image storage uses Firebase tokens, verified inspector authorization, owner paths and signed URLs. Diagnostics require no storage access. |
| Firestore | Explicit record mirrors and retry queues; trusted tombstone trigger watches only `visual_inspections`. Do not add a diagnostics mirror or trigger. Existing Cloud Functions deployment is not part of the Spark diagnostics implementation. |
| Firmware | `firmware/esp32_ph_sensor/esp32_ph_sensor.ino` now contains the supplied V3.1 source. It uses Preferences, explicit serial commands and `/sensor_tests`; it retains TLS CA/hostname validation, reconnects, UID checks and token refresh. ESP32-CAM files were not changed. |
| Calibration | V3.1 code directly defines `CalibrationData { uint32_t version; float voltage7; float voltage4; }`, asserts 12 bytes, and loads `aquasense/phcal21` after exact blob-length and range checks. Values are millivolts. Startup opens Preferences read-only. |
| Credentials | Local `secrets.h` is ignored. Example headers contain placeholders; do not print or copy local credentials into reports. |
| Tools | Flutter, Dart, Node, Firebase CLI, Java, backend dependencies and Arduino IDE CLI are present. Arduino IDE config resolves ESP32 core 3.3.12 and ArduinoJson 7.4.3. |

The firmware serial compatibility and calibration layout are material limitations,
not evidence that the connected device has been tested. No production deployment,
data mutation, flashing or flash erase is authorized.

## Evidence supplied after initial audit

The user confirmed the exact `uint32_t version; float voltage7; float voltage4;`
layout and millivolt units. The extracted V3.1 integration package was found at
`C:/Users/JohnL_HCK/Downloads/AquaSense_V3_1_Integration/` and inspected directly.
It contains the actual sketch, CA bundle and rule fragment, but no credentials.
The old pH sketch was replaced at the user-specified canonical path after this
audit. Only the supplied `sensor_tests`
rule was merged; its `stable` field must be **true**, rather than accepting an
unstable snapshot. This agrees with firmware's stable-only publishing guard.

The supplied sketch already checks expected database URL, authenticated UID,
calibration size/version/ranges, both per-boot verification flags, stable sample
window, token lifetime, clock and Wi-Fi. It disarms on Wi-Fi loss and serial
STOP/NEW/TESTLED/TESTPH, has no insecure TLS fallback and cannot classify actual
spoiled fish. In-flight synchronous HTTPS requests may finish after STOP is typed.
The integration copy changes only NVS handle lifetime/access: boot read-only,
explicit manual calibration/reset own their writable handles. The original
supplied source is preserved in `build/aquasense-v31-before/supplied-v31.ino`.

User-reported physical preliminary checks: compilation/upload, recovered NVS,
Wi-Fi, secure authentication, UID match, VERIFY7=7.040 and VERIFY4=3.995 passed.
These are not checks independently performed by this agent, nor scientific fish
freshness validation. Production sensor test delivery remains pending.
