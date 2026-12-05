# AquaSense Independent Bangus Freshness Validation Protocol (Step 52-D.2)

> **Document Status:** `PROPOSED_PROTOCOL_PENDING_ADVISER_APPROVAL`  
> **Target Species:** Bangus (*Chanos chanos*)  
> **Execution Status:** `PHYSICAL DATA COLLECTION PENDING`  
> **Official AI Classification Status:** `DISABLED`

---

## 1. Research Context & Targeted Technical Corrections

The AquaSense project integrates IoT pH sensor monitoring, computer vision (evaluating Gills, Eyes, and Skin/Scales), and mobile analytics for Bangus (*Chanos chanos*) freshness monitoring.

Prior experimental Colab model evaluations (Step 52-B and 52-C) established critical dataset limitations (unverified historical labels, confidence screening failure with 0 qualified threshold configs, severe class imbalance, and weak Spoiled recall).

This protocol defines an independent, scientifically consistent, and reproducible physical validation methodology. Step 52-D.2 introduces targeted technical corrections:
1. **Sequence Rule Enforced:** Visual inspection images (Gills, Eyes, Skin/Scales) **MUST** be captured on intact specimens *before* any scalpel incision, tissue homogenate extraction, or destructive sampling.
2. **Firmware Tolerance Alignment:** Reconciled buffer verification tolerance with actual firmware `constexpr float VERIFY_TOLERANCE = 0.10f` (±0.10 pH for pH 4.01 and 7.00 buffers).
3. **Removal of Unsubstantiated pH Limits:** Removed hardcoded 5.0–8.5 pH limits. Clarified sensor calibrated range (4.0–7.0), extrapolated domain, technical validity, and biological interpretation.
4. **Optional Surface pH Testing:** Made longitudinal surface pH testing optional and subject to adviser approval if specialized flat-surface electrodes are available. Primary method remains dorsal muscle homogenate extraction (1:10 w/v).
5. **Reference Provenance Enforced:** Requiring protocol approval ID, assessor ID, independent assessment ID, and resolved panel agreement before verifying ground-truth labels.

---

## 2. Ethical, Health, and Safety Disclaimers

> [!CAUTION]
> **FOOD SAFETY WARNING:** Specimen fish used in experimental freshness monitoring, temperature decay tracking, or spoilage evaluation **MUST NEVER BE CONSUMED**. All fish specimens subject to ambient spoilage testing or chemical/pH analysis must be disposed of safely following biological waste guidelines.

> [!IMPORTANT]
> **RESEARCH ADVISER APPROVAL REQUIREMENT:** This protocol, its proposed sampling design, and sensory rubric must be formally reviewed and approved by the research adviser and a qualified fisheries or food science specialist prior to executing physical data collection.

---

## 3. Equipment & Materials Inventory

| Category | Equipment / Tool | Specification / Requirement |
| --- | --- | --- |
| **Specimens** | Whole Fresh Bangus (*Chanos chanos*) | Intact, uneviscerated, acquired directly from verified sources |
| **Sensory Evaluation** | Stainless Steel Trays, Color Reference Cards | Standard white matte background surface, clean lighting |
| **pH Sensor** | AquaSense ESP32 pH Sensor Unit | Analog pH probe, DFRobot interface, ESP32 microcontroller |
| **pH Reference** | Benchtop / Portable Digital pH Meter | Calibrated with standard buffers (pH 4.01, pH 7.00; ±0.10 pH tolerance) |
| **Sample Prep** | Distilled Water, Glass Beakers, Scalpel | Deionized/distilled water for homogenate extraction |
| **Smartphone** | Android / iOS Device | Standard mobile camera, optical autofocus, unedited JPEG/PNG |
| **IoT Camera** | ESP32-CAM (OV2640) | Standard AquaSense Wi-Fi camera capture node |
| **Environment** | Digital Thermometer & Hygrometer | Ambient temperature (°C) and relative humidity (%) |

---

## 4. Proposed Sampling Design Options & Sequence Rule

Destructive muscle tissue extraction for pH measurement alters the specimen for subsequent evaluation. Visual captures must precede tissue extraction under both proposed options:

```mermaid
flowchart LR
    A["1. Intact Fish Specimen Intake"] --> B["2. Multi-Camera Visual Captures (Gills, Eyes, Scales)"]
    B --> C["3. QIM Sensory Panel Evaluation"]
    C --> D["4. Scalpel Incision & 1:10 Muscle Homogenate Extraction"]
    D --> E["5. Triplicate pH Sensor Measurements"]
```

### Option A: Predefined Destructive Assessment Endpoints (Cross-Sectional Batch Design)
- **Design:** Separate groups of fish specimens are assigned to predefined timepoints (e.g., Group A at 0h, Group B at 24h, Group C at 48h).
- **Advantage:** Eliminates physical damage from prior tissue removal on subsequent readings.
- **Session Ratio:** 1 session per physical fish specimen.

### Option B: Non-Destructive Longitudinal Tracking with Terminal Destructive Sampling
- **Design:** Non-destructive visual inspection (Gills, Eyes, Skin/Scales) and optional surface pH measurements conducted at 0h, 24h, and 48h. Destructive muscle tissue homogenate sampling conducted only at the terminal session (48h).
- **Advantage:** Enables longitudinal visual decay tracking on the same biological specimen.
- **Session Ratio:** 3 sessions per physical fish specimen.

---

## 5. Strict Data Partitioning Rule (No Specimen Leakage)

> [!WARNING]
> **ZERO SPECIMEN-LEVEL LEAKAGE REQUIREMENT:** All images, sessions, and measurements belonging to a single physical fish specimen (`fish_id`) **MUST** reside within the exact same dataset partition (`PILOT_VAL`, `EXPANDED_VAL`, or `RESERVED_TEST`). Distributing images of the same fish across multiple partitions is strictly prohibited.

---

## 6. Document Mapping

- Correction Report: [`AQUASENSE_STEP_52D_CORRECTION_REPORT.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_STEP_52D_CORRECTION_REPORT.md)
- Adviser Checklist: [`AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_RESEARCH_ADVISER_APPROVAL_CHECKLIST.md)
- Capture Guidelines: [`AQUASENSE_BANGUS_CAPTURE_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_BANGUS_CAPTURE_CHECKLIST.md)
- pH Protocol: [`AQUASENSE_PH_MEASUREMENT_PROTOCOL.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_PH_MEASUREMENT_PROTOCOL.md)
- Reference Labeling Guidelines: [`AQUASENSE_REFERENCE_LABELING_GUIDELINES.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_REFERENCE_LABELING_GUIDELINES.md)
- Data Targets: [`AQUASENSE_DATA_COLLECTION_TARGETS.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_DATA_COLLECTION_TARGETS.md)
- Data Dictionary: [`AQUASENSE_VALIDATION_DATA_DICTIONARY.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_VALIDATION_DATA_DICTIONARY.md)
- Field Test Checklist: [`AQUASENSE_FIELD_TEST_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_FIELD_TEST_CHECKLIST.md)
