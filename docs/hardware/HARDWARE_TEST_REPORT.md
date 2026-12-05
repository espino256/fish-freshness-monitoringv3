# Hardware integration test report

Updated 2026-11-26. The repository was inspected and software integration was extended. No physical ESP32 communication, firmware flashing, or calibration was performed in this environment.

| Area | Status | Evidence / limit |
|---|---|---|
| Existing architecture audit | PASSED | Existing Flutter camera, per-part inference, Firebase repositories/history, Supabase storage, firmware, and local rules were inspected. See `FILE_DEPENDENCY_MAP.md`. |
| ESP32-CAM snapshot service | PASSED | Local URL validation, actual HTTP/JPEG validation, MIME, dimensions and 2 MiB cap, timeout, one transient retry, concurrent request coalescing. Tests in `test/esp32_camera_service_test.dart`. |
| Flutter analyzer | PASSED | `flutter analyze`: no issues found. |
| Flutter tests | PASSED | `flutter test -r expanded`: 136 tests passed, including responsive layout coverage. |
| Firebase rules emulator | PASSED | Database and Storage emulator suite passed 7/7. The local-only `firebase.rules-test.json` avoids occupied default ports. Production rules were untouched. |
| Flutter Web release build | PASSED | Built `build/web` using values read from ignored `supabase/.env`, passed as Dart defines. |
| Android debug APK | PASSED | Built `build/app/outputs/flutter-apk/app-debug.apk` with local Supabase Dart defines. |
| Firebase production rules | PASSED | No local/deployed rules changed. Current inspection schema disallows calibration status and pH device/timestamp association fields. |
| Supabase private image flow | PASSED | Existing `SupabaseStorageService` and `CloudHistoryService` upload/read-back/hash flow is reused. |
| AI model routing | PASSED | Existing model files and per-part route remain unchanged. |
| pH firmware schema/auth audit | PASSED | Existing dedicated Firebase device auth, verified TLS, `/telemetry`, `/readings`, server timestamp flow inspected. No Admin credential use. |
| pH interface and voltage safety | BLOCKED | Module part number, output range, voltage conditioning, and confirmed wiring are absent. Do not connect an unknown output to GPIO34. |
| pH calibration | BLOCKED | No actual pH 4/7 buffer voltage measurements or confirmed probe specs. Calibration stays disabled; firmware does not publish uncalibrated pH. |
| Firmware compilation | NOT RUN | `arduino-cli` is unavailable in PATH. |
| Physical ESP32 communication | NOT RUN | No hardware/network access used. Test from Settings on the device LAN. |
| Camera Web CORS / mixed content | BLOCKED | Must verify actual web origin and headers on the device LAN. HTTPS-hosted pages cannot directly fetch this HTTP camera. |

## Remaining physical checklist

- Verify camera startup and `/capture` JPEG response at its actual IP; use Settings → Devices & Sensors → Test camera connection.
- Confirm Camera Online/Offline transition using actual success and a stale timeout.
- Check browser CORS from the exact app origin; avoid public camera exposure and browser security workarounds.
- Verify pH module model/output range and safe GPIO34 signal conditioning before connecting.
- Calibrate against standard buffers and record actual voltages before enabling publication.
- Verify the Firebase device account has only the `ph_device` role.
- Confirm telemetry timestamps, stale/offline behavior after disconnect, and reconnection.
- Verify explicit pH/image association and private image read-back after application restart.

