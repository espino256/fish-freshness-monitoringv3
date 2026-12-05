# Hardware file dependency map

## Flutter path

```mermaid
flowchart TD
  Main[lib/main.dart] --> Shell[lib/screens/app_shell.dart]
  Shell --> CamScreen[lib/screens/camera_screen.dart]
  Shell --> Dash[lib/screens/dashboard_screen.dart]
  Shell --> Settings[lib/screens/settings_screen.dart]
  Shell --> History[lib/screens/history_screen.dart]
  CamScreen --> CamSvc[lib/services/camera_service.dart]
  CamScreen --> Validate[lib/services/visual_inspection_service.dart]
  CamScreen --> Inference[lib/services/ai_inference_service.dart]
  Inference --> Runtime[lib/services/ai/ai_runtime.dart]
  Inference --> Models[lib/models/experimental_ai.dart]
  CamScreen --> Cloud[lib/services/cloud_history_service.dart]
  Cloud --> Storage[lib/services/supabase_storage_service.dart]
  Cloud --> Firebase[(Firebase visual_inspections)]
  Storage --> Bucket[(Private Supabase fish-inspections)]
  Shell --> Workspace[lib/services/workspace_data.dart]
  Workspace --> Monitoring[lib/services/monitoring_repository.dart]
  Monitoring --> Telemetry[lib/models/telemetry.dart]
  Monitoring --> RTDB[(Firebase telemetry + readings)]
  Settings --> Prefs[lib/core/app_preferences.dart]
  Prefs --> Store[(SharedPreferences)]
```

The existing per-part model selection is `ExperimentalFishModel.forPart` in `lib/models/experimental_ai.dart`; assets and export configuration remain unchanged in `pubspec.yaml`.

## Firmware path

```mermaid
flowchart LR
  CamSketch[firmware/esp32_cam/esp32_cam.ino] --> Pins[camera_pins.h]
  CamSketch --> CamSecrets[local secrets.h\nfrom secrets.example.h]
  CamSketch --> CamLib[ESP32 camera + HTTP server APIs]
  CamSketch --> Routes[/capture, /stream, /control]
  PhSketch[firmware/esp32_ph_sensor/esp32_ph_sensor.ino] --> PhSecrets[local secrets.h\nfrom secrets.example.h]
  PhSketch --> ADC[GPIO34 ADC1 + averaging]
  PhSketch --> Auth[Firebase Auth REST sign-in\nESP32 device account]
  Auth --> RTDB[HTTPS RTDB PATCH\n/telemetry + /readings]
  Reference[firmware/esp32_cam/reference/] -. legacy sample sources .-> CamSketch
```

## Relevant tree

```text
android/app/src/main/AndroidManifest.xml
android/app/src/main/res/xml/network_security_config.xml
assets/models/                         # Existing five TFLite model files
docs/hardware/
  HARDWARE_ARCHITECTURE.md
  FILE_DEPENDENCY_MAP.md
  HARDWARE_SETUP.md
  WIRING_GUIDE.md
  HARDWARE_TEST_REPORT.md
firmware/
  esp32_cam/
    esp32_cam.ino                      # Active authenticated sketch
    camera_pins.h                      # Existing board pins
    secrets.example.h                  # Placeholder template
    reference/                          # Legacy sample + unused server sources
  esp32_ph_sensor/
    esp32_ph_sensor.ino
    secrets.example.h
lib/
  core/app_preferences.dart
  screens/{app_shell,camera_screen,dashboard_screen,history_screen,settings_screen}.dart
  services/{camera_service,monitoring_repository,cloud_history_service,supabase_storage_service,visual_inspection_service,ai_inference_service}.dart
  models/{telemetry,ph_measurement,visual_inspection_history}.dart
test/esp32_camera_service_test.dart
database.rules.json                   # Read-only during this implementation
firebase.rules-test.json              # Local emulator ports for security-rule tests
```
