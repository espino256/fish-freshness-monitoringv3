# AquaSense AI Qualification Checklist (Step 52-C Baseline)

Status legend: `PASSED` | `FAILED` | `PENDING` | `BLOCKED`

## 1. Artifact Integrity & Provenance

| Check ID | Requirement | Gills V3 | Eyes V5 P1 | Skin/Scales V4 P1 | Evidence / Notes |
| --- | --- | :---: | :---: | :---: | --- |
| `ART-01` | Experimental backup ZIP CRC, safety & manifest verification | **PASSED** | **PASSED** | **PASSED** | 121 entries across 3 ZIPs, 0 errors |
| `ART-02` | Keras checkpoint SHA-256 provenance verified | **PASSED** | **PASSED** | **PASSED** | Drive hash for Gills V3; local ZIP hashes for Eyes V5 & Scales V4 |
| `ART-03` | Float32 TFLite export & Keras→TFLite parity (`<= 1e-4`) | **PASSED** | **BLOCKED** | **BLOCKED** | Gills V3 `max_diff = 7.63e-6`; Eyes V5 & Scales V4 not exported |
| `ART-04` | Hash-pinned manifest & fail-closed loader in Flutter | **PASSED** | **BLOCKED** | **BLOCKED** | `GillsModelManifest` (`e59bd950...`); Eyes/Scales disabled |

## 2. Engineering Parity & Flutter Integration

| Check ID | Requirement | Gills V3 | Eyes V5 P1 | Skin/Scales V4 P1 | Evidence / Notes |
| --- | --- | :---: | :---: | :---: | --- |
| `ENG-01` | Official freshness classification fail-closed (`Inconclusive`) | **PASSED** | **PASSED** | **PASSED** | Verified in `freshness_interpreter.dart` & `cloud_history_service.dart` |
| `ENG-02` | Physical Android `flutter_litert` parity (`tensor diff == 0`, `score diff <= 1e-4`) | **PASSED** (2 JPEGs) | **BLOCKED** | **BLOCKED** | Reconciled in `AQUASENSE_GILLS_PARITY_EVIDENCE_RECONCILIATION.md` |
| `ENG-03` | Multi-sample Android parity across Fresh/Mod/Spoiled, PNG, camera & ESP32-CAM | **PENDING** | **BLOCKED** | **BLOCKED** | Only 2 Spoiled gallery JPEGs tested on Android so far |
| `ENG-04` | Model-specific preprocessing parity (`PIL_BILINEAR` + EXIF + EfficientNetB0) | N/A | **BLOCKED** | **BLOCKED** | Current `gills_pixels` uses TF half-pixel bilinear & no EXIF |
| `ENG-05` | Manifest/code flag alignment (`flutter_runtime_verified`, `gills_original_image_parity_test.dart`) | **PENDING** | **BLOCKED** | **BLOCKED** | Discrepancies documented; do not flip blindly |
| `ENG-06` | ROI-cropped inference pipeline (if required by model training) | **PENDING** | **BLOCKED** | **BLOCKED** | Flutter currently feeds full image only |
| `ENG-07` | Web browser runtime parity | **BLOCKED** | **BLOCKED** | **BLOCKED** | `ai_runtime_web.dart` intentionally unavailable |

## 3. Dataset Governance & Independent Scientific Validation

| Check ID | Requirement | Gills V3 | Eyes V5 P1 | Skin/Scales V4 P1 | Evidence / Notes |
| --- | --- | :---: | :---: | :---: | --- |
| `VAL-01` | Historical split separation & near-duplicate screening | **PASSED** | **PASSED** | **PASSED** | 28 quarantined in Gills V4; 0 cross-split dHash candidates in Eyes V5 / Scales V4 |
| `VAL-02` | Manual image quality & ROI reviews completed | **PENDING** | **PENDING** | **PENDING** | 115/118 Eyes val & 105/106 Scales val still `PENDING` |
| `VAL-03` | Independent Bangus specimen IDs & verified freshness reference labels | **PENDING** | **PENDING** | **PENDING** | `reference_label_verified=False`, `physical_specimen_verified=False` |
| `VAL-04` | Paired actual pH measurements (`Manual Entry` / `ESP32 DevKit V1`) | **PENDING** | **PENDING** | **PENDING** | Required in Step 53 physical Bangus validation |
| `VAL-05` | Adequate class balance & Spoiled/Moderate representation | **FAILED** | **PENDING** | **FAILED** | Gills has 7 Moderate val / 6 test; Scales V4 has 13.79% Spoiled recall & 3.55:1 imbalance |
| `VAL-06` | Smartphone + ESP32-CAM cross-domain evaluation | **PENDING** | **PENDING** | **PENDING** | Historical datasets lack ESP32-CAM domain stratification |

## 4. Safety Screening, Calibration & Release Gate

| Check ID | Requirement | Gills V3 | Eyes V5 P1 | Skin/Scales V4 P1 | Evidence / Notes |
| --- | --- | :---: | :---: | :---: | --- |
| `SAF-01` | Confidence screening gate (`cov>=0.70`, `acc>=0.95`, `min_recall>=0.60`, `0` critical Spoiled errors) | **FAILED** (V4 screen: 0/3,030) | **FAILED** (0/4,040) | **FAILED** (0/4,040) | 0 qualified configurations across all 11,110 tested rows |
| `SAF-02` | Probability calibration verified | **PENDING** | **PENDING** | **PENDING** | All models emit uncalibrated raw softmax scores |
| `SAF-03` | Wrong-part & non-fish rejection validated | **PENDING** | **PENDING** | **PENDING** | Visual checks measure luminance/variance only |
| `SAF-04` | Locked reserved test evaluation post-qualification | **PASSED** (V3 test) | **PENDING** | **PENDING** | Eyes (134) & Scales (106) reserved tests remain untouched |
| `REL-01` | Official Freshness Classification & Deployment Sign-Off | **BLOCKED (`NO-GO`)** | **BLOCKED (`NO-GO`)** | **BLOCKED (`NO-GO`)** | Official classification remains disabled across all parts |
