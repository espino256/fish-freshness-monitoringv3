# AquaSense AI Inspection Data Flow & Cloud Persistence Architecture (Step 52-F)

> **Purpose:** Detailed architectural specification for end-to-end inspection data flow, camera capture integration, visual ROI framing, invalid-image safeguards, and cloud persistence in Firebase and Supabase.

---

## 1. End-to-End Visual Inspection Data Flow

```mermaid
sequenceDiagram
    autonumber
    actor User
    participant AppUI as Flutter Camera / Gallery UI
    participant ESP32Cam as ESP32-CAM IoT Module
    participant Preproc as VisualInspectionService
    participant AIRegistry as Multi-Model AI Registry
    participant LiteRT as LiteRT CPU Interpreter
    participant CloudStorage as Supabase Storage (fish-inspections)
    participant DB as Firebase Database / Firestore (/visual_inspections)

    User->>AppUI: 1. Select Anatomical Part (Gills / Eyes / Scales)
    alt Smartphone / Gallery
        User->>AppUI: 2a. Capture / Pick Image
    else ESP32-CAM Stream
        ESP32Cam->>AppUI: 2b. Stream Frame Capture
    end
    AppUI->>Preproc: 3. Prepare Image (Quality Check & EXIF Transpose)
    Preproc-->>AppUI: 4. Image Usability Decision (Usable / Quality Rejected)
    AppUI->>AIRegistry: 5. Route to Part Model
    AIRegistry->>LiteRT: 6. Run Float32 Inference
    LiteRT-->>AIRegistry: 7. Output Softmax Scores [Fresh, Moderate, Spoiled]
    AIRegistry-->>AppUI: 8. Return ExperimentalAiResult (Official Verdict = Inconclusive)
    AppUI->>CloudStorage: 9. Upload Raw Image (Supabase 'fish-inspections' Bucket)
    AppUI->>DB: 10. Persist Inspection Record with SHA-256 & pH Link
```

---

## 2. Reconciled Production Cloud Persistence Paths

Analysis of the active Flutter codebase ([`lib/services/cloud_history_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/cloud_history_service.dart), [`lib/services/firebase_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/firebase_service.dart), [`lib/services/firestore_sync_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/firestore_sync_service.dart), and [`lib/core/config/supabase_config.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/core/config/supabase_config.dart)) establishes the exact production cloud paths:

### 2.1 Firebase Realtime Database & Firestore Paths
- `/telemetry`: Transient ESP32 pH sensor stream (owned by firmware; no AI/history writes).
- `/readings`: Archived sensor readings stream.
- `/sensor_tests`: Diagnostic buffer logs (`TESTBUFFER4` and `TESTBUFFER7` snapshots).
- `/measurement_history`: Confirmed, user-saved pH measurement history records.
- `/visual_inspections`: Visual inspection records and AI diagnostic reports.
- `/analyses`: Visual analysis records stream.

### 2.2 Supabase Storage Architecture
- **Production Bucket Name:** `fish-inspections` (`SupabaseConfig.bucket = 'fish-inspections'`).
- **Object Path Shape:** `inspections/{part}/{timestamp}_{sha256_prefix}.jpg` (or `{fish_id}/{session_id}/{image_id}_{fish_part}.jpg`).
- **Metadata Attributes:** `bucket`, `objectPath`, `bytes`, `sha256`.

---

## 3. Invalid Image & Out-of-Domain Safeguards

Confidence score thresholding alone is **insufficient** to reject non-fish objects, wrong species, wrong parts, or bad captures because deep neural networks output overconfident scores on out-of-domain inputs.

AquaSense enforces multi-layer safeguards:

```mermaid
flowchart TD
    A["Raw Image Input"] --> B{"Image Usability Check\n(Resolution, Aspect, Corruption)"}
    B -->|Corrupted / Extreme Blur| C["Reject: Quality Check Failed"]
    B -->|Usable| D{"Anatomical Target Review\n(Manual ROI Framing)"}
    D -->|Wrong Part / Non-Fish| E["Reject: Target Region Mismatch"]
    D -->|Verified Target| F{"AI Model Inference"}
    F -->|Score < 0.85| G["Experimental Verdict: Inconclusive"]
    F -->|Score >= 0.85| H["Experimental Verdict: Named Category\n(Official Verdict = Inconclusive)"]
```

1. **Pre-Inference Usability Filter:** Rejects corrupted files, images exceeding 10 MB, resolution below 100x100 px, or extreme blur.
2. **User Target Region Selector:** [`FishRegionSelector`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/widgets/fish_region_selector.dart) requires users to explicitly align the anatomical region (Gills, Eyes, or Skin/Scales).
3. **Manual Quality Review Gate:** In Step 52-D dataset pipelines, manual quality review marks images `APPROVED`, `REJECTED`, or `NEEDS_CROP`.
4. **Softmax Confidence Threshold:** Abstains as `Inconclusive` when maximum softmax score is below `0.85`.
5. **Fail-Closed Official Verdict Guard:** Unconditionally sets official classification verdict to `VisualFreshness.inconclusive`.
