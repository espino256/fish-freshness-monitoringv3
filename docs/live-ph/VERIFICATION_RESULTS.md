# Continuation verification

Date: 2026-12-06, Asia/Manila. No production or hardware writes were performed.

| Suite | Previous reported baseline | Final continuation | Change |
|---|---:|---:|---:|
| Flutter VM/widget tests | 275 | 281 passed | +6 new tests |
| Chrome tests | 10 | 28 passed | +18 additional browser executions |
| Firebase emulator suite | 83 | 84 passed | +1 live-stream role/isolation test |
| Total reported test executions | 368 | 393 passed | +25 |

The total follows the user's reporting scheme: a test exercised on VM and
Chrome counts as two executions, not two unique test cases. The previous ten
cloud-retry Chrome cases still pass. Extended browser coverage adds sixteen
sensor-monitor tests and two Dashboard tests. No final test failures remain.
The separate C++ firmware CTest target passes (one target covering boot,
verification, START/FISH/LIVE, transport recovery, STOP and diagnostic isolation).
It is not added to the comparable 393 total.

| Check | Actual result / evidence |
|---|---|
| flutter analyze | PASS, no issues, 30.3s; build/ph-live-analyze-final.log |
| Full Flutter suite | PASS, 281, 85s; build/ph-live-flutter-regression.log |
| Focused sensor/Dashboard/settings suite | PASS, 23; build/ph-live-focused-final.log |
| Chrome cloud/recovery/Dashboard suite | PASS, 28, exit 0; build/ph-live-chrome-regression.log |
| RTDB/Firestore/legacy Storage + existing Node tests | PASS, 84, script exit 0; build/ph-live-emulators.log |
| C++ firmware state target | PASS, 1/1; build/ph-live-host.log |
| ESP32 sketch compilation | PASS, final source: 1,063,288 bytes program storage (81%), 49,136 bytes globals (14%); build/ph-live-arduino-final.log |
| Credential-pattern scan | PASS, 232 files, zero findings; build/ph-live-credential-scan.log |
| Configuration example | Placeholder-only check passed; actual local settings retained in ignored secrets.h |
| Current-workspace preservation | 186 of 192 hashed baseline files unchanged; six intended baseline-file edits, one additional existing emulator-test append, four new source/test files; CHANGE_AUDIT.json |
| New Web / Android builds | NOT RUN in this continuation; earlier verified artifacts retained |
| Production publishing, Dashboard on a physical device, Wi-Fi/STOP physical tests | PENDING; not executed |

## Exact executed regression commands

Run from the project root:

```powershell
$env:AQUASENSE_IMAGE_LIB_PATH = (Resolve-Path build/native-image-host/Release/aquasense_image.dll).Path
flutter.bat analyze
flutter.bat test --no-pub --reporter expanded
flutter.bat test --no-pub test/dashboard_live_ph_test.dart test/sensor_monitor_test.dart test/sensor_management_panel_test.dart --reporter expanded
firebase.cmd --config firebase.cloud-test.json emulators:exec --only database,firestore,storage --project demo-aquasense "npm.cmd --prefix tools test"
flutter.bat test --no-pub --platform chrome --concurrency=1 test/cloud_inspection_retry_test.dart test/sensor_monitor_test.dart test/dashboard_live_ph_test.dart --verbose
```

This machine retains Flutter 3.41.8's Windows CanvasKit test-serving problem.
The existing helper served the identical installed SDK assets to the isolated
test browser; no app, SDK or test assertions were modified by the helper:

```powershell
# In another terminal, take TEST_DEBUG_PORT from this run's DevTools URL:
node tools/chrome-canvaskit-workaround.mjs TEST_DEBUG_PORT C:/src/flutter
```

The emulator suite again emitted its previously observed rules-runtime
NullPointerException during shutdown after the successful 84-test/script exit.
This is reported separately from test assertions; no failed assertion is hidden.

## Firmware compile and state tests

Arduino CLI 1.5.1 and the installed esp32:esp32 3.3.12 toolchain were used. The
missing ArduinoJson library was supplied from the already-cached 7.4.3 ZIP in
Arduino15/staging/libraries. It was extracted to
build/validation/ph-libraries/ArduinoJson-7.4.3; no global library installation,
download, firmware upload or hardware serial session was required.

```powershell
$arduinoPath = 'C:\Program Files\Arduino IDE\resources\app\lib\backend\resources\arduino-cli.exe'
& $arduinoPath compile --jobs 2 --fqbn esp32:esp32:esp32 --libraries build/validation/ph-libraries --build-path build/validation/ph-live firmware/esp32_ph_sensor

$cmakePath = 'C:/Program Files/Microsoft Visual Studio/18/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe'
& $cmakePath -S test/firmware -B build/ph-live-host
& $cmakePath --build build/ph-live-host --config Release
& 'C:/Program Files/Microsoft Visual Studio/18/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/ctest.exe' --test-dir build/ph-live-host -C Release --output-on-failure
```

The compile-only firmware output is under build/validation/ph-live. It embeds
local device settings and is not a public distributable. ARTIFACTS.json records
hashes only. Firmware compile success does not prove actual calibration,
authentication, TLS, RF connectivity, sampling accuracy or successful RTDB writes.

## Credential scan and preservation

```powershell
python tools/scan-client-secrets.py lib assets web android firmware/esp32_ph_sensor/esp32_ph_sensor.ino firmware/esp32_ph_sensor/publishing_mode.h firmware/esp32_ph_sensor/secrets.example.h build/web build/app/outputs/flutter-apk/app-arm64-debug.apk
```

This checks privileged credential patterns in current client sources, the safe
firmware source/template and the retained earlier Web/APK artifacts. The ignored
local firmware secret header/binary is intentionally not a publication target.
The scanner is not an exhaustive secret detector or proof of prior Git history.
No new Web/APK compilation is implied by scanning retained artifacts.

## Intermediate failures and remaining blockers

Two iterations of the new Dashboard test failed on fixture/assertion mistakes:
a future diagnostic timestamp and an expected badge count of one where the UI
has two. The fixture time and both badge expectations were corrected, and the
full final suite passed. Production validators/UI were not weakened to pass.
The first compile lacked ArduinoJson; using its cached archive resolved it.

No newly introduced unresolved analyzer/test/compile failure is accepted as a
pass. Earlier blockers remain unchanged: live Supabase authorization/policy
execution and configuration approval; disabled stale-token revocation; real
cross-device/lifecycle/private-preview acceptance; universal APK Windows native
metadata locks; physical sensor/camera acceptance. Production and physical
rollout remain subject to separate explicit authorization.
