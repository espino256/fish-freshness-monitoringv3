# Hardware setup

## Flutter application

1. Install the Flutter SDK version compatible with `pubspec.yaml` (Dart `^3.10.7`) and Android Studio or the matching platform build tools.
2. From the repository root, run `flutter pub get`.
3. Keep the existing `supabase/.env` local file in place. It is ignored by Git; do not copy its values into firmware.
4. Run the application using the existing Firebase configuration. Sign in with an authorized inspector account for cloud inspection saves.
5. In Settings â†’ Devices & Sensors, set the camera base URL, control URL, and snapshot endpoint. Defaults are `http://192.168.1.11`, `http://192.168.1.11:81`, and `http://192.168.1.11/capture`.
6. Test the camera. Enter its camera password when asked; the app does not store it. A successful test means it received a valid JPEG, not merely that an address was saved.

Android permits cleartext only for the configured initial ESP32-CAM host in `network_security_config.xml`; TLS remains required for Firebase and Supabase. If the ESP32-CAM is assigned another LAN IP, update the Android allowlist and rebuild. Flutter Web must be on the same LAN and use an origin listed exactly in camera `CAMERA_ALLOWED_ORIGIN`. HTTPS-hosted web pages cannot access an HTTP camera due to browser mixed-content rules. Do not disable browser security or expose the camera to the public internet.

## ESP32-CAM AI Thinker

The active sketch is `firmware/esp32_cam/esp32_cam.ino`. The old `reference/CameraWebServer.ino` sample is not compiled with it.

1. Install Arduino IDE and Espressif's Arduino-ESP32 platform with `esp_camera`, ESP HTTP server, mDNS, and mbedTLS headers available.
2. Copy `firmware/esp32_cam/secrets.example.h` to the Git-ignored `firmware/esp32_cam/secrets.h` (a local file may already exist; preserve it).
3. Set Wi-Fi SSID/password, a unique camera password of at least 16 characters, and the exact Flutter Web origin if using web. Leave the origin restrictive; never use `*`.
4. Select an AI Thinker ESP32-CAM board and a partition scheme with sufficient app space/PSRAM support.
5. Compile the sketch locally. Do not flash until the pinout, power supply, and local camera are checked. This work did not flash or physically test a device.
6. After startup, confirm the IP from the serial monitor/router and update app preferences. `/capture` is now served on port 80; `/stream` is port 80 and `/control` is port 81.

## ESP32 DevKit V1 pH device

1. Confirm the exact pH interface board model, supply voltage, output range, and any conditioning circuit before wiring. None is identified in this repository.
2. Confirm the analog signal cannot exceed the ESP32 ADC pin limit over the entire module supply and fault range. Add a correctly rated divider or level conditioner if required. Do not connect an unknown or potentially 5 V output directly to GPIO34.
3. Copy `firmware/esp32_ph_sensor/secrets.example.h` to the ignored local `secrets.h`; set Wi-Fi, Firebase project values, and the dedicated `ph_device` account. Never put an Admin SDK key in firmware.
4. The example intentionally has calibration disabled (`PH_CALIBRATION_CONFIRMED false`). Keep it that way until the module output is measured in standard pH 4.00 and 7.00 buffers.
5. Derive slope and offset from those measured voltages using the formula in `WIRING_GUIDE.md`, review the readings, then enable calibration locally.
6. Compile locally before connecting. Firmware will not publish pH while calibration is unconfirmed or the sensor is in an ADC rail/error state.

## Credential note

Earlier firmware sources and the example templates contained credential-like values. The tracked copies were replaced with placeholders and local secret files are ignored. Rotate Wi-Fi and device-account credentials that may have been committed or shared previously. Firebase API keys are project identifiers and still must be restricted in Firebase configuration; they are not Admin credentials.

## Verification commands

Run from the repository root in PowerShell. The emulator config is isolated to the local rule tests and uses ports 29000/29199; it does not change deployment configuration.

```powershell
flutter pub get
flutter analyze
flutter test -r expanded
firebase emulators:exec --only database,storage --project demo-aquasense --config firebase.rules-test.json "npm test --prefix tools"

$supabaseEnv = @{}
foreach ($line in Get-Content supabase/.env) {
  if ($line -match '^\s*([^#][^=]+)\s*=\s*(.*)$') {
    $supabaseEnv[$Matches[1].Trim()] = $Matches[2].Trim().Trim('"').Trim("'")
  }
}
flutter build web --release --no-pub "--dart-define=SUPABASE_URL=$($supabaseEnv['SUPABASE_URL'])" "--dart-define=SUPABASE_PUBLISHABLE_KEY=$($supabaseEnv['SUPABASE_PUBLISHABLE_KEY'])"
flutter build apk --debug --no-pub "--dart-define=SUPABASE_URL=$($supabaseEnv['SUPABASE_URL'])" "--dart-define=SUPABASE_PUBLISHABLE_KEY=$($supabaseEnv['SUPABASE_PUBLISHABLE_KEY'])"
```

For local Arduino compilation, after configuring the ignored `secrets.h` files and installing the ESP32 board package, use the FQBN that matches your Arduino-ESP32 package (commonly `esp32:esp32:esp32cam` for AI Thinker and `esp32:esp32:esp32` for DevKit V1):

```powershell
arduino-cli compile --fqbn esp32:esp32:esp32cam firmware/esp32_cam
arduino-cli compile --fqbn esp32:esp32:esp32 firmware/esp32_ph_sensor
```

Never put actual secrets in command history. The current test/build results are in `HARDWARE_TEST_REPORT.md`.

