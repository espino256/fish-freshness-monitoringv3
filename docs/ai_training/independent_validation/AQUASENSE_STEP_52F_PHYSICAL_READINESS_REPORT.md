# AquaSense Step 52-F Physical Testing Readiness Report

> **Document Version:** 1.0.0  
> **Status:** `PHYSICAL_TESTING_READINESS_COMPLETE_PENDING_ADVISER_SIGN_OFF`  
> **Target Species:** Bangus (*Chanos chanos*)  
> **Official AI Classification Status:** `DISABLED` (`officialClassificationEnabled = false`)

---

## 1. Executive Summary & Readiness Verdict

Step 52-F completes the final targeted physical testing readiness preparation for the AquaSense Bangus (*Chanos chanos*) freshness monitoring research study. All preparation artifacts, hardware preflight instructions, first-specimen execution protocols (`FISH001`), multi-model integration plans, cloud persistence reconciliations, and offline validation utilities are 100% complete and verified.

> [!IMPORTANT]
> **READINESS VERDICT:** All technical, software, firmware, and dataset validation infrastructure is **100% READY**. Physical data collection is currently **BLOCKED** solely by pending research adviser and specialist formal signature on form [`AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md).

---

## 2. Summary of Step 52-F Accomplishments & Reconciliations

### 2.1 Model Contracts & Integration Plan Reconciliations (Task 1)
- **Embedded Normalization:** Clarified that both MobileNetV2 (Gills V3) and EfficientNetB0 (Eyes V5 / Scales V4) receive raw RGB float32 pixels in range `[0.0, 255.0]`. Keras EfficientNetB0 incorporates internal rescaling (`scale = 1/255`).
- **Resizing & EXIF Contracts:** Preserved Gills V3's TensorFlow-compatible bilinear resizing and no-EXIF-transpose contract. Specified historical PIL bilinear resizing and EXIF transpose contracts for Eyes V5 and Scales V4, noting that PIL and Flutter bilinear resizing are not assumed numerically identical.
- **Threshold & Screening Distinction:** Confirmed threshold `0.85` is unqualified for Eyes V5 and Scales V4 (`0/4,040` qualified threshold configs). Distinguished Gills V3's previous reserved test screening pass from Gills V4's dataset screening failure.
- **Latency Targets:** Marked mobile CPU latency targets ($\le 100\text{ ms}$) as unverified engineering objectives.

### 2.2 Production Cloud Persistence Reconciliation (Task 2)
Inspection of active Flutter code ([`lib/services/cloud_history_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/cloud_history_service.dart), [`lib/services/firebase_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/firebase_service.dart), and [`lib/core/config/supabase_config.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/core/config/supabase_config.dart)) re-confirmed exact production data paths:
- `/telemetry`: Transient ESP32 sensor telemetry.
- `/readings`: Archived sensor readings.
- `/sensor_tests`: Buffer diagnostic snapshots (`TESTBUFFER4` / `TESTBUFFER7`).
- `/measurement_history`: Confirmed pH measurement history records.
- `/visual_inspections` & `/analyses`: Visual inspection & AI records.
- Supabase Storage Bucket: `fish-inspections` (`SupabaseConfig.bucket = 'fish-inspections'`).

### 2.3 Hardware Preflight & Sequence Rule Alignment (Tasks 3 & 4)
- **Firmware Tolerance:** Reconciled buffer verification tolerance with actual firmware `constexpr float VERIFY_TOLERANCE = 0.10f` (±0.10 pH for pH 4.01 and 7.00 buffers).
- **Mandatory Sequence Rule:** Enforced the rule that original visual inspection images (Gills, Eyes, Skin/Scales) **MUST** be captured on intact specimens before scalpel incision or dorsal muscle homogenate extraction.
- **Optional Surface pH Testing:** Made longitudinal surface contact pH testing optional and subject to adviser approval if specialized flat-surface electrodes are available. Primary method remains 1:10 dorsal muscle homogenate extraction.

---

## 3. Offline Validation Utility & Regression Test Results (Task 7)

```bash
$ python docs/ai_training/independent_validation/validate_independent_collection.py --test
=== RUNNING OFFLINE VALIDATION UTILITY REGRESSION TESTS (STEP 52-F) ===
[TEST 01] Required Headers Integrity Check... PASSED
[TEST 02] Blank Template Detection Check... PASSED (TEMPLATE VALID — PHYSICAL DATA COLLECTION PENDING)
[TEST 03] Incomplete Triplicate pH Replicates Test... PASSED
[TEST 04] Duplicate pH Replicate Index Test... PASSED
[TEST 05] Duplicate Primary Key Identifier Test... PASSED
[TEST 06] Foreign Key Inconsistency Test... PASSED
[TEST 07] Invalid Timestamp Format Test... PASSED
[TEST 08] Unverified Reference & Missing Protocol Approval Test... PASSED
[TEST 09] Incomplete Camera Captures (Missing Parts) Test... PASSED
[TEST 10] Specimen Cross-Partition Leakage Test... PASSED
[TEST 11] Path Traversal Safety Test... PASSED
[TEST 12] QIM Out-of-Bounds Score Detection Test... PASSED
------------------------------------------------------------
ALL 12 VALIDATION UTILITY REGRESSION TESTS PASSED SUCCESSFULLY!
```

- **Actual Collection CSV Status:** All 7 collection templates in `docs/ai_training/independent_validation/` contain exactly 0 data rows (headers only).
- **Active TFLite Hashes:** All 7 active `.tflite` model files matched baseline SHA-256 digests 100%.

---

## 4. Final Pre-Collection Equipment, Approvals, & Blockers Matrix

| Category | Item / Artifact | Status | Action Required Before Physical Testing |
| --- | --- | --- | --- |
| **Approvals** | Adviser Approval Form ([`AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md)) | **PENDING** | Obtain physical signature from Research Adviser and Fisheries Specialist. |
| **Approvals** | Sampling Design Option Selection | **PENDING** | Adviser must select Option A (Cross-Sectional Batch) or Option B (Longitudinal Tracking). |
| **Approvals** | 16-Point Sensory QIM Rubric | **PENDING** | Adviser sign-off on sensory demerit scoring scheme and dual-assessor consensus rules. |
| **Hardware** | ESP32 pH Sensor Unit & USB Cable | **READY** | Verify Pin 34 wiring and connect to PC via Arduino IDE Serial Monitor (115200 baud). |
| **Hardware** | Fresh Calibration Buffers (pH 4.01 & 7.00) | **READY** | Prepare fresh buffer solutions at 25°C ± 2°C; run `VERIFY7` and `VERIFY4` (±0.10 pH tolerance). |
| **Hardware** | Smartphone Camera Device | **READY** | Clean lens, set 4:3 native ratio, verify optical autofocus, disable OS filters/beautification. |
| **Hardware** | ESP32-CAM (OV2640) Module | **READY** | Mount on rigid overhead bracket 15 cm above white matte tray; verify SVGA/UXGA JPEG stream. |
| **Materials** | Distilled Water, Beakers, Scalpels, Kimwipes | **READY** | Prepare wash bottle, clean glass beakers, nitrile gloves, and sterile scalpels for homogenate extraction. |
| **Software** | Offline Validator (`validate_independent_collection.py`) | **READY** | Run post-collection audit after entering physical data into templates. |

---

## 5. EXACT NEXT RECOMMENDED TASK

**Step 53 (Physical Data Collection & Model Re-Evaluation):**
1. Present [`AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md) to the research adviser for signature and sampling option selection.
2. Procure 15 Tier 1 pilot Bangus (*Chanos chanos*) specimens.
3. Execute physical preflight checklist ([`AQUASENSE_HARDWARE_PREFLIGHT_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_HARDWARE_PREFLIGHT_CHECKLIST.md)).
4. Execute pilot specimen collection following [`AQUASENSE_FISH001_FIRST_SPECIMEN_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_FISH001_FIRST_SPECIMEN_CHECKLIST.md).
5. Audit populated CSV templates using `validate_independent_collection.py`.
6. Supply verified dataset to `tools/gills_v4_workflow.py` for Gills V4 re-training, Eyes/Scales Keras-to-TFLite export, and formal qualification screening.
