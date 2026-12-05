# AquaSense Independent Validation Data Collection Target Estimates

> **Document Purpose:** Define proposed planning estimates for pilot and expanded Bangus (*Chanos chanos*) validation targets to guide dataset design and statistical planning.

---

## 1. Addressing Historical AI Vulnerabilities

Historical evaluation (Step 52-B) identified key model vulnerabilities requiring physical validation:
1. **Gills Moderate Sample Scarcity:** Gills V4 validation set contains only **7 Moderate images** (and reserved test has only 6).
2. **Eyes Spoiled Misclassification:** Eyes V5 Phase 1 had 11 unthresholded critical Spoiled errors (2 `Spoiled→Fresh`, 9 `Spoiled→Moderate`).
3. **Skin/Scales Spoiled Recall Collapse:** Scales V4 Phase 1 achieved 69.81% validation accuracy but suffered a **13.79% Spoiled recall** (missing 25 of 29 Spoiled images).
4. **Camera Domain Gap:** Historical models lacked dedicated ESP32-CAM field captures.

---

## 2. Proposed Collection Planning Estimates

> [!IMPORTANT]
> **ESTIMATES PENDING ADVISER APPROVAL:** The sample targets below represent proposed research estimates for statistical planning. They **DO NOT** guarantee 90% model accuracy, improved Spoiled recall, or automatic AI qualification. Final sample sizes must be formally approved by the research adviser based on a justified statistical power analysis.

### 2.1 Tier 1: Pilot Collection Planning Estimate (15 Independent Fish)
- **Primary Goal:** Operational workflow verification of dual-camera capture, pH 2-point buffer verification, and offline data validation.
- **Specimens:** **15 independent Bangus fish** (`fish_id`: FISH001 to FISH015).

#### Sampling Option A: Predefined Destructive Assessment Endpoints (Cross-Sectional Batch)
- **Sessions:** 15 total sessions (1 session per fish specimen).
- **Anatomical Images:** **90 total images** (30 Gills, 30 Eyes, 30 Skin/Scales).
  - 45 Smartphone / 45 ESP32-CAM captures.
- **pH Measurements:** 45 triplicate pH readings.
- **QIM Assessments:** 15 reference ratings.

#### Sampling Option B: Non-Destructive Longitudinal Tracking with Terminal Destructive Sampling
- **Sessions:** 45 total sessions (3 timepoint sessions per fish at 0h, 24h, 48h).
- **Anatomical Images:** **270 total images** (90 Gills, 90 Eyes, 90 Skin/Scales).
  - 135 Smartphone / 135 ESP32-CAM captures.
- **pH Measurements:** 135 triplicate pH readings.
- **QIM Assessments:** 45 reference ratings.

---

### 2.2 Tier 2: Expanded Validation Planning Estimate (60 Independent Fish)
- **Primary Goal:** Statistically robust multi-camera evidence for formal model qualification screening.
- **Specimens:** **60 independent Bangus fish** (`fish_id`: FISH016 to FISH075).

#### Sampling Option A (Cross-Sectional Batch)
- **Sessions:** 60 total sessions.
- **Anatomical Images:** **360 total images** (120 Gills, 120 Eyes, 120 Skin/Scales) + 90 negative samples.
- **pH Measurements:** 180 triplicate pH readings.
- **QIM Assessments:** 60 reference ratings.

#### Sampling Option B (Longitudinal Tracking)
- **Sessions:** 180 total sessions.
- **Anatomical Images:** **1,080 total images** (360 Gills, 360 Eyes, 360 Skin/Scales) + 90 negative samples.
- **pH Measurements:** 540 triplicate pH readings.
- **QIM Assessments:** 180 reference ratings.

---

## 3. Comparative Summary Table

| Metric | Pilot Estimate (Option A / Option B) | Expanded Estimate (Option A / Option B) | Planning Rationale |
| --- | ---: | ---: | --- |
| **Independent Fish Specimens** | **15 / 15** | **60 / 60** | Independent biological replication (not duplicate photos) |
| **Total Evaluation Sessions** | **15 / 45** | **60 / 180** | Session count depends on selected sampling option |
| **Total Anatomical Images** | **90 / 270** | **360 / 1,080** | Equal split between Smartphone and ESP32-CAM |
| **Negative / Out-of-Domain Samples** | 15 / 15 | 90 / 90 | Validates Inconclusive fallback & wrong-part rejection |
| **Triplicate pH Readings** | 45 / 135 | 180 / 540 | Validates pH correlation |
| **QIM Reference Assessments** | 15 / 45 | 60 / 180 | Replaces unverified historical internet labels |

---

## 4. Biological Independence & Partitioning Rule

> [!WARNING]
> Multiple photos or sessions of the same physical fish (`fish_id`) do **NOT** count as independent biological specimens. To prevent data leakage, all sessions and photos of a given `fish_id` must be grouped into the same partition (`PILOT_VAL`, `EXPANDED_VAL`, or `RESERVED_TEST`).
