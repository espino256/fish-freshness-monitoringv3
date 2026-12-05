# AquaSense First Specimen Execution Checklist (`FISH001`)

> **Illustrative Specimen ID:** `FISH001` (First pilot specimen for operational workflow verification)  
> **Purpose:** Step-by-step operational checklist for executing data collection on the first physical Bangus (*Chanos chanos*) specimen.  
> **Scope:** Pilot workflow verification only. Passing `FISH001` verifies data entry, sensor stability, and validation tooling; it **DOES NOT** constitute official AI model qualification.

---

## Pre-Requisites & Approvals

- [ ] **Research Adviser Sign-Off:** Form [`AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md) signed by Research Adviser and Fisheries Specialist.
- [ ] **Sampling Option Approved:** Adviser selected Option A (Cross-Sectional Batch) or Option B (Longitudinal Tracking).
- [ ] **Hardware Pre-Flight Complete:** [`AQUASENSE_HARDWARE_PREFLIGHT_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_HARDWARE_PREFLIGHT_CHECKLIST.md) complete (`VERIFY7` & `VERIFY4` passed within ±0.10 pH).
- [ ] **Safety Gear:** Nitrile gloves, lab coat, protective eyewear, sterile scalpel, distilled water wash bottle, Kimwipes, clean glass beakers.

---

## Phase 1: Specimen Intake & Registration (`specimen_registry.csv`)

1. Procure fresh intact Bangus specimen (`FISH001`).
2. Measure ambient storage temperature (°C) and record intake details in `specimen_registry.csv`:
   - `fish_id`: `FISH001`
   - `species`: `Chanos chanos`
   - `supplier_source`: e.g., "Navotas Fish Port"
   - `acquisition_timestamp`: ISO 8601 UTC (e.g., `2026-12-05T06:00:00Z`)
   - `storage_condition`: `ICED` / `REFRIGERATED` / `AMBIENT`
   - `storage_temperature_celsius`: Measured temp (°C)
   - `physical_specimen_verification_status`: `TRUE`

---

## Phase 2: Session Registration (`measurement_sessions.csv`)

1. Assign initial measurement session `SESS001` in `measurement_sessions.csv`:
   - `session_id`: `SESS001`
   - `fish_id`: `FISH001`
   - `assessment_timestamp`: ISO 8601 UTC timestamp
   - `location`: "AquaSense Testing Laboratory"
   - `ambient_temperature_celsius`: Measured room temp (°C)
   - `ambient_humidity_percent`: Measured humidity (%)
   - `assessor_primary`: Lead researcher ID
   - `session_verification_status`: `TRUE`

---

## Phase 3: MANDATORY SEQUENCE STEP — Visual Captures (BEFORE Tissue Extraction)

> [!IMPORTANT]
> **VISUAL CAPTURE FIRST:** All visual inspection images (Gills, Eyes, Skin/Scales) **MUST** be captured on the intact specimen *before* any scalpel incision or tissue homogenate extraction!

1. **Gills Capture (`GILLS`):** Lift operculum with clean plastic probe. Focus on red filaments.
   - Capture via Smartphone -> Save `FISH001_SESS001_GILLS_SMARTPHONE.jpg`.
   - Capture via ESP32-CAM -> Save `FISH001_SESS001_GILLS_ESP32CAM.jpg`.
2. **Eyes Capture (`EYES`):** Turn head sideways, avoid corneal glare (< 20%). Focus on lens.
   - Capture via Smartphone -> Save `FISH001_SESS001_EYES_SMARTPHONE.jpg`.
   - Capture via ESP32-CAM -> Save `FISH001_SESS001_EYES_ESP32CAM.jpg`.
3. **Skin/Scales Capture (`SCALES`):** Align lateral line, capture 10x10 cm section.
   - Capture via Smartphone -> Save `FISH001_SESS001_SCALES_SMARTPHONE.jpg`.
   - Capture via ESP32-CAM -> Save `FISH001_SESS001_SCALES_ESP32CAM.jpg`.
4. **Compute SHA-256 Checksums:** Compute SHA-256 hex digest for all 6 raw image files.
5. **Log Images in `image_capture_manifest.csv`:** Ensure `dataset_partition = PILOT_VAL`.

---

## Phase 4: Independent QIM Sensory Panel Assessment (`independent_reference_assessments.csv`)

1. Assessor 1 and Assessor 2 independently rate 8 sensory attributes (Gills, Eyes, Skin/Scales; 0–2 points each; max 16 points).
2. Panel reaches consensus on overall category (`Fresh`, `Moderate`, `Spoiled`).
3. Log assessment in `independent_reference_assessments.csv`:
   - `reference_assessment_id`: `REF001`
   - `session_id`: `SESS001`
   - `fish_id`: `FISH001`
   - `assessor_id`: Panel identifier
   - `assessor_role`: `FISHERIES_EXPERT` / `TRAINED_PANELIST`
   - `sensory_qim_total_score`: Integer sum (0–16)
   - `overall_reference_label`: Consensus category
   - `disagreement_resolved`: `TRUE`
   - `reference_verification_status`: `TRUE`
   - `notes`: Include protocol approval reference (e.g., `AQUASENSE_QIM_BANGUS_V1.1`)

---

## Phase 5: Destructive Muscle Homogenate & Triplicate pH Measurements (`ph_measurements.csv`)

1. **Extraction Timestamp:** Record exact timestamp of scalpel incision (`extraction_timestamp`). Verify `extraction_timestamp` is later than visual image capture timestamps.
2. **Homogenate Preparation:** Excise 5.0 g skinless dorsal muscle. Homogenize in 45.0 mL distilled water (1:10 w/v dilution). Stir for 60 seconds and allow solids to settle.
3. **Replicate 1:** Submerge probe supernatant. Wait 15–30s for stability. Log `PH001`, `measurement_method = HOMOGENATE`, `measurement_replicate_index = 1`.
4. **Replicate 2:** Rinse probe with distilled water. Submerge in supernatant. Log `PH002`, `index = 2`.
5. **Replicate 3:** Rinse probe. Submerge in supernatant. Log `PH003`, `index = 3`.
6. **Replicate Consistency:** Confirm standard deviation across 3 readings is <= 0.10 pH units.

---

## Phase 6: Manual Quality Review & Offline Validation Audit

1. **Log Quality Reviews (`image_quality_review.csv`):** Record quality review status (`APPROVED`, `REJECTED`, or `NEEDS_CROP`) for all 6 images.
2. **Execute Offline Data Validation Utility:**
   ```bash
   python docs/ai_training/independent_validation/validate_independent_collection.py
   ```
3. **Verify Output:** Confirm utility processes `FISH001` entries and reports `DATASET INTEGRITY PASSED — PHYSICAL COLLECTION VALIDATED` with 0 errors.
