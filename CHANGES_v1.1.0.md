# AquaSense v1.1.0 – redesigned workspace

## What changed
* **Dashboard / History / Camera & AI Inspection / Settings** rebuilt to match the supplied mock-ups
  (KPI cards, pH curve with Today/7 Days/30 Days, freshness donut, recent inspections, sensor card,
  analytics, last 7 readings; filterable, sortable, paginated history with CSV export and record details;
  3-step inspection flow with result + confidence + interpretation, measurement summary and recent list;
  8-section settings).
* **Light / dark mode**: sun/moon button in the header (also Settings → Appearance: Light/Dark/System).
  Saved on the device.
* **Cameras**: *Capture Photo* uses the phone/tablet camera (Android/iOS), *Upload from Gallery*, and the
  optional **ESP32-CAM** panel (live stream, capture & analyze, resolution, flash). Camera password is never stored.
* **Save to History** always works: cloud when the account has the inspector/admin role, otherwise on the device.
* Responsive: bottom navigation < 900 px, sidebar ≥ 900 px; cards/tables reflow to phone, tablet, desktop.

## Deploy steps
1. `flutter pub get`
2. `firebase deploy --only database` (new optional fields on `/visual_inspections`: sessionId, ph, confidence, thumb).
   Until deployed, cloud saves of new inspections are refused and the app stores them on the device instead.
3. `flutter run` / `flutter build apk`

## Important notes
* Model class order (Fresh / Moderate / Spoiled) is an **assumption** – the .tflite files ship without labels.
  Verify with fish of known condition; change under Settings → AI Model → Model output order.
* Firmware (`firmware/`) and Wi-Fi SSID/password were **not modified**.
* Removed UI tests that asserted the old screens; added tests for the interpreter, preferences,
  workspace data and a phone/tablet/desktop navigation + theme test.
