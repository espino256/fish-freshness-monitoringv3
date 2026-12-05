# Hardware architecture

## Current repository state

The application is an existing Flutter system. The hardware path extends its existing `CameraScreen`, `MonitoringRepository`, `WorkspaceData`, `CloudHistoryService`, and `SupabaseStorageService`; it does not add a second history or upload system.

The ESP32-CAM implementation is the authenticated sketch at `firmware/esp32_cam/esp32_cam.ino`. Its `/capture` route is now available on port 80, which matches the app's default `http://192.168.1.11/capture`; `/stream` also uses port 80 and camera controls use port 81. The previous sample sketch and its unused web-server sources were moved to `firmware/esp32_cam/reference/` so Arduino IDE compiles one camera service and one `setup()` function. They are retained for reference.

The pH firmware is `firmware/esp32_ph_sensor/esp32_ph_sensor.ino`. It samples ADC1 GPIO34, averages 32 samples, converts ADC readings using the ESP32 API, and publishes only after local calibration is explicitly enabled. The local `secrets.h` is intentionally ignored by Git. The repository does not identify the pH interface board, its analog output range, any divider/conditioner, or measured buffer voltages.

## Data flow

```mermaid
flowchart LR
  subgraph Camera[Local camera network]
    CAM[AI Thinker ESP32-CAM\n/capture JPEG]
  end
  subgraph Flutter[Flutter application]
    UI[CameraScreen\nsource + fish part]
    CVS[CameraService\nLAN checks + JPEG validation]
    VIS[VisualInspectionService\nimage validation + preprocessing]
    AI[AiInferenceService\nselected per-part model]
    CH[CloudHistoryService]
    SS[SupabaseStorageService]
    WS[WorkspaceData]
    MR[MonitoringRepository]
  end
  subgraph Cloud[Existing cloud services]
    FB[(Firebase RTDB\ntelemetry, readings, inspections)]
    SB[(Private Supabase bucket\nfish-inspections)]
  end
  PH[ESP32 DevKit V1\nGPIO34 + pH module]
  CAM -->|JPEG over local HTTP| CVS --> UI
  UI --> VIS --> AI --> UI
  UI -->|authorized inspection save| CH
  CH --> SS -->|private upload + read-back hash| SB
  CH -->|inspection metadata| FB
  PH -->|device-authenticated HTTPS\n/telemetry + /readings| FB
  FB --> MR --> WS --> UI
```

## Record separation

- `/telemetry/{deviceUid}` is the mutable latest ESP32 record.
- `/readings/{readingId}` is append-only device history.
- `/measurement_history/{measurementId}` stores a human-recorded fish/session pH association.
- `/visual_inspections/{inspectionId}` stores image-inspection metadata and the Supabase object reference.
- Supabase `fish-inspections` remains private and owns the inspection image bytes.

The current inspection rules allow an optional numeric `ph` and `sessionId`, but do not allow pH measurement timestamp, device ID, or calibration status fields. Capture time is displayed during the current session but is not part of the current cloud schema. The app therefore asks for explicit confirmation before associating current telemetry, filters recorded measurements by the entered fish/session ID, and does not claim those extra fields were persisted. The local and production security rules were not changed.

## Known limits

- The current Firebase telemetry shape has no calibration-status or device-status field. Firmware refuses to publish when calibration is unconfirmed; the app labels calibration state as â€œNot reported by the current Firebase telemetry schema.â€
- Direct ESP32-CAM access is local-network-only. A public HTTPS-hosted Flutter web page cannot fetch an HTTP camera because browsers block mixed content. The camera's exact CORS origin must be set in its ignored local `secrets.h`. A separate trusted HTTPS gateway would be needed for remote capture.
- The mobile app sends only the ESP32-CAM's own Basic-auth password to the configured local camera endpoint. Firebase and Supabase credentials are not sent to the camera.

