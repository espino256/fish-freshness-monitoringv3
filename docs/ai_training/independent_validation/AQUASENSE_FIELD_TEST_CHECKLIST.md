# AquaSense Field & Laboratory Validation Checklist (Step 52-D.2)

> **Target User:** AquaSense Research Team & Quality Control Personnel  
> **Purpose:** Operational step-by-step execution checklist for physical Bangus (*Chanos chanos*) freshness data collection.

---

## Phase 1: Pre-Flight Setup & Buffer Verification

- [ ] **Research Adviser Sign-Off:** Confirm protocol, sampling option (Option A or B), and sensory rubric have been signed off.
- [ ] **Safety Gear:** Don disposable nitrile gloves, lab coat, and eye protection.
- [ ] **pH 2-Point Calibration Buffers:** Verify pH 4.01 and pH 7.00 buffers are at 25°C ± 2°C.
- [ ] **ESP32 pH Sensor:** Power ESP32 board, run `esp32_ph_sensor.ino`. Perform 2-point buffer verification (`VERIFY7` & `VERIFY4`). Confirm readings pass within **±0.10 pH** (`VERIFY_TOLERANCE`). Do NOT run `CAL7`/`CAL4`/`RESET` during routine intake.
- [ ] **Reference Benchtop pH Meter:** Turn on reference meter, verify 2-point calibration, record slope.
- [ ] **Distilled Water & Wipes:** Prepare wash bottle with fresh distilled water and Kimwipes.
- [ ] **Smartphone Camera:** Clean lens, ensure 4:3 ratio, optical autofocus, disable OS auto-enhancements.
- [ ] **ESP32-CAM Node:** Mount ESP32-CAM module on fixed overhead bracket, verify Wi-Fi stream / SD logging.
- [ ] **Lighting & Surface:** Set up 5500K LED panel illumination over standard white matte background tray.

---

## Phase 2: Specimen Intake & Registration

- [ ] **Acquire Bangus Specimen:** Inspect fish for intact operculum, eyes, and scales.
- [ ] **Assign Unique Specimen ID:** Assign `fish_id` (e.g. `FISH001`).
- [ ] **Record Intake Metadata in `specimen_registry.csv`:**
  - `species`: `Chanos chanos`
  - `supplier_source`: e.g. "Navotas Fish Port"
  - `acquisition_timestamp`: ISO 8601 UTC
  - `storage_condition`: `ICED` / `REFRIGERATED` / `AMBIENT`
  - `storage_temperature_celsius`: Measured temp (°C)
  - `physical_specimen_verification_status`: `TRUE`

---

## Phase 3: MANDATORY SEQUENCE STEP — Visual Image Captures (BEFORE Tissue Sampling)

> [!IMPORTANT]
> Visual inspection images **MUST BE CAPTURED FIRST** on the intact specimen before any scalpel incision or tissue homogenate extraction!

- [ ] **Position Specimen:** Lay fish flat on standard matte background tray under 5500K LED lighting.
- [ ] **Smartphone Camera Captures:**
  - [ ] **Gills (`GILLS`):** Lift operculum with clean probe, focus on red filaments, capture.
  - [ ] **Eyes (`EYES`):** Turn head sideways, avoid corneal glare (< 20%), capture orbit.
  - [ ] **Skin/Scales (`SCALES`):** Align lateral line, capture 10x10 cm mid-body section.
- [ ] **ESP32-CAM IoT Captures:**
  - [ ] Trigger ESP32-CAM capture for Gills, Eyes, and Skin/Scales.
- [ ] **Save & Hash Original Files:**
  - Preserve original filenames. Save in `docs/ai_training/independent_validation/images/raw/`.
  - Compute SHA-256 for every image file.
  - Log image entries in `image_capture_manifest.csv`.

---

## Phase 4: Independent Reference Sensory Rating (QIM)

- [ ] **Assign Session ID:** Create `session_id` (e.g. `SESS001`) in `measurement_sessions.csv`.
- [ ] **Dual Independent Sensory Evaluation:**
  - Assessor 1 rates Gills (Color, Mucus, Odor), Eyes (Clarity, Shape), Skin/Scales (Sheen, Adhesion, Elasticity). Max score 16 points.
  - Assessor 2 rates all parameters independently without viewing Assessor 1 scores.
- [ ] **Determine Category by Panel Consensus:**
  - Assign consensus `gills_reference_label`, `eyes_reference_label`, `scales_reference_label`, `overall_reference_label` (`Fresh`, `Moderate`, `Spoiled`).
- [ ] **Resolve Disagreements:** If minor disagreement, conduct joint review. If major unresolved dispute, mark `overall_reference_label = Inconclusive` and set `reference_verification_status = FALSE`.
- [ ] **Log Ratings in `independent_reference_assessments.csv`:** Ensure `reference_verification_status = TRUE` only when verified with protocol ID.

---

## Phase 5: Destructive Muscle Homogenate & Calibrated pH Measurement

- [ ] **Rinse Probe:** Wash electrode thoroughly with distilled water and blot dry.
- [ ] **Prepare Homogenate:** Excise 5.0 g dorsal muscle tissue *after* visual captures are complete. Homogenize in 45.0 mL distilled water (1:10 w/v).
- [ ] **Immerse Sensor Probe:** Lower probe gently into liquid supernatant (DO NOT force glass bulb into solid flesh!).
- [ ] **Monitor Stability:** Allow 15–30 seconds for reading to stabilize within ±0.02 pH.
- [ ] **Record Triplicate Readings:**
  - Replicate 1 -> Log in `ph_measurements.csv` (`ph_measurement_id = PH001`, `measurement_method = HOMOGENATE`, `measurement_replicate_index = 1`).
  - Rinse probe -> Replicate 2 -> Log (`PH002`, `index = 2`).
  - Rinse probe -> Replicate 3 -> Log (`PH003`, `index = 3`).
- [ ] **Check Replicate Deviation:** Confirm standard deviation across 3 readings is <= 0.10 pH.

---

## Phase 6: Image Quality Review & Offline Validation Audit

- [ ] **Perform Manual Quality Review:**
  - Inspect each image for focus, glare, and target part alignment.
  - Record decision (`APPROVED`, `REJECTED`, or `NEEDS_CROP`) in `image_quality_review.csv`.
- [ ] **Run Offline Validation Utility:**
  - Execute: `python docs/ai_training/independent_validation/validate_independent_collection.py`
  - Verify output checks foreign keys, timestamps, 2-point pH calibration, triplicate replicates, and specimen partition grouping.
  - Confirm utility outputs `TEMPLATE VALID — PHYSICAL DATA COLLECTION PENDING` (or `DATASET INTEGRITY PASSED` once populated).
