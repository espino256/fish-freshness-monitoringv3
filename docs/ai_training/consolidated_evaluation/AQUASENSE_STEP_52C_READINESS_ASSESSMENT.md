# AquaSense Step 52-C: AI Model Readiness & Flutter Integration Gap Assessment

> **System:** AquaSense (`Chanos chanos` / Bangus Freshness Monitoring) | **Official Classification:** `DISABLED` | **Release Gate:** `NO-GO`

## 1. Executive Summary & Candidate Distinction

Following Step 52-B consolidation ([`AQUASENSE_CONSOLIDATED_AI_EVALUATION.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/consolidated_evaluation/AQUASENSE_CONSOLIDATED_AI_EVALUATION.md)), **highest historical accuracy does not equal deployment qualification**:

| Fish Part | Highest-Accuracy Historical Candidate | Historical Val Accuracy | Macro F1 | Confidence Screening Qualified | Qualified Deployment Candidate? | Current Flutter App Status |
| --- | --- | ---: | ---: | ---: | --- | --- |
| **Gills** | **Gills V3** (`MobileNetV2`) | **90.48%** (95/105 V4-val) | 0.8336 | `0 / 3,030` (V4 screen); `0.85` passed V3 reserved test (`85.71%` cov, `100%` acc) | **NO** (experimental Android-only) | Active experimental inference on Android CPU only; official result `Inconclusive` |
| **Eyes** | **Eyes V5 Phase 1** (`EfficientNetB0`) | **81.36%** (96/118) | 0.8143 | `0 / 4,040` | **NO** | Disabled (`legacy Eyes V4` asset inactive) |
| **Skin/Scales** | **Scales V4 Phase 1** (`EfficientNetB0`) | **69.81%** (74/106) | 0.6124 | `0 / 4,040` (`13.79%` Spoiled recall) | **NO** | Disabled (`legacy Scales V3` assets inactive) |

---

## 2. Per-Model Technical Readiness Assessment (Task 2)

Full machine-readable specifications are recorded in [`aquasense_model_compatibility_matrix.json`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/consolidated_evaluation/aquasense_model_compatibility_matrix.json).

### 2.1 Gills V3 (`aquasense_gills_v3_model.tflite`)

- **Training & Validation:** Training completed (`Phase 1`, best epoch `10/18`, MobileNetV2). Historical validation: `90.65%` on original `107` val; `90.48%` on V4 quarantined `105` val; `91.43%` raw (`85.71%` coverage / `100%` accepted accuracy at `0.85` threshold) on `105` reserved test. Independent specimen validation: **PENDING**.
- **Tensor & Preprocessing Contract:** `[1, 224, 224, 3]` `float32` RGB `[0, 255]`, internal MobileNetV2 `Rescaling(1/127.5, -1)`, TensorFlow half-pixel bilinear resize, **no EXIF transpose**, full-image input, output `[1, 3]` `float32` uncalibrated softmax (`Fresh: 0, Moderate: 1, Spoiled: 2`).
- **Artifacts & Runtime:** Keras checkpoint in Drive (`e0f47d47...`); TFLite bundled locally (`assets/models/aquasense_gills_v3_model.tflite`, `9,563,456` bytes, SHA-256 `dd335663...`, Keras→TFLite max diff `7.63e-6`). Android `flutter_litert 4.2.0` CPU compatible; Web blocked.
- **Limitations:** Only `7` Moderate val / `6` Moderate test images (caused `0` qualified configs in V4 `3,030`-config screening because `4/7 = 57.14% < 60%`); unverified specimen identities; no EXIF transpose for rotated phone camera photos; wrong-part/non-fish rejection unvalidated.

### 2.2 Eyes V5 Phase 1 (`eyes_v5_phase1_best.keras`)

- **Training & Validation:** Training completed (`15` epochs, best epoch `12`, EfficientNetB0 frozen backbone). Historical validation: `81.36%` accuracy, `0.8143` macro F1 on `118` images (`96/118`; `2 Spoiled→Fresh`, `9 Spoiled→Moderate`). Reserved test (`134` images): untouched. Independent validation: **PENDING**.
- **Tensor & Preprocessing Contract:** `[1, 224, 224, 3]` `float32` RGB `[0, 255]`, EfficientNetB0 internal ImageNet normalization (no external normalization), **PIL decode + `exif_transpose=true` + `PIL_BILINEAR`**, full-image input, output `[1, 3]` (`Fresh: 0, Moderate: 1, Spoiled: 2`).
- **Artifacts & Runtime:** `.keras` checkpoint (`19,037,640` bytes, SHA-256 `47f6717d...`) verified inside Eyes V5 backup ZIP; **no TFLite export** for V5 (bundled `aquasense_eyes_model.tflite` is disabled legacy Eyes V4).
- **Limitations:** `0/4,040` qualified threshold configs; `115/118` val images still `PENDING` quality/ROI review; `11` critical Spoiled errors unthresholded; uncalibrated softmax; incompatible with Gills' TF-resize / no-EXIF pipeline.

### 2.3 Skin/Scales V4 Phase 1 (`scales_v4_phase1_best.keras`)

- **Training & Validation:** Training completed (`10` epochs, best epoch `6`, EfficientNetB0 frozen backbone with moderated class weights). Historical validation: `69.81%` accuracy, `0.6124` macro F1 on `106` images (`74/106`), **Spoiled recall collapsed to `13.79%` (`4/29`, `2 Spoiled→Fresh`, `23 Spoiled→Moderate`)**. Reserved test (`106` images): untouched. Independent validation: **PENDING**.
- **Tensor & Preprocessing Contract:** `[1, 224, 224, 3]` `float32` RGB `[0, 255]`, EfficientNetB0 internal normalization, **PIL decode + `exif_transpose=true` + `PIL_BILINEAR`**, full-image input, output `[1, 3]` (`Fresh: 0, Moderate: 1, Spoiled: 2`).
- **Artifacts & Runtime:** `.keras` checkpoint (`19,037,669` bytes, SHA-256 `6254ff61...`) verified inside Scales V4 backup ZIP; **no TFLite export** for V4 (bundled Scales TFLite files are disabled legacy V3 assets).
- **Limitations:** `0/4,040` qualified configs (mathematically impossible to pass `60%` minimum class recall via rejection because unthresholded Spoiled recall is `13.79%`, and `37.93%` even in Scales V3 Phase 2); `3.5541:1` training imbalance (`74` Spoiled vs. `263` Moderate); `105/106` val images `PENDING` quality/ROI review.

---

## 3. Current Flutter AI Architecture Review (Task 4, Read-Only)

Detailed gap rows are tracked in [`aquasense_flutter_integration_gaps.csv`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/consolidated_evaluation/aquasense_flutter_integration_gaps.csv).

- **Fish-Part & Model Selection:** [`camera_screen.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/screens/camera_screen.dart) selects `FishPart` (`gills`, `eyes`, `skinScales`) via `_selectPart()` and resolves `_model` via `ExperimentalFishModel.forPart(_part)` (plus a legacy `_prefs?.useFineTunedScales` branch that selects between two disabled Scales V3 enums). [`ExperimentalFishModel`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/models/experimental_ai.dart) gates execution via `experimentalInferenceEnabled => this == gills`.
- **Native Android Inference & Web Restriction:** [`AiInferenceService`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai_inference_service.dart) serializes inference requests on a single async queue, verifies `GillsModelManifest.load()` (`e59bd950...`) and `.tflite` SHA-256 (`dd335663...`) in [`loadModelBytes()`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/ai_runtime.dart), and executes [`_infer`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/ai_runtime_native.dart) inside `Isolate.run` using `flutter_litert` CPU (`threads = 2`). [`ai_runtime_web.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/ai_runtime_web.dart) fails closed with `ExperimentalAiStatus.runtimeUnavailable`.
- **Preprocessing Implementation:** [`VisualInspectionService`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/visual_inspection_service.dart) enforces `<=10 MiB`, `100×100` to `16 MP`, single-frame JPEG/PNG, luminance mean `[0.08, 0.96]`, and variance `>= 0.002`. For `FishPart.gills` JPEGs, it invokes native [`gills_jpeg.c`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/native/gills_jpeg.c) (`libjpeg-turbo 2.1.4`, `JDCT_IFAST`, fancy chroma upsampling, no EXIF transpose) + `aquasense_resize_rgb` (TF half-pixel float32 bilinear). For `eyes` and `skinScales`, it decodes via Dart `image` + `img.bakeOrientation(image)` before calling `gills_pixels.resizeRgb`.
- **Confidence Handling & Inconclusive Safeguards:** `ExperimentalAiResult.experimentalPrediction` requires `experimentalInferenceEnabled`, `classMappingVerified`, finite softmax sum within `1e-5` of `1.0`, unique argmax, and `modelScore >= 0.85`. Regardless of experimental prediction, [`interpretExperimentalPrediction`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/freshness_interpreter.dart) unconditionally returns `VisualFreshness.inconclusive` (`confidence: null`) for official classification.
- **Persistence, Firebase, Supabase & pH Association:** [`CloudHistoryService.saveInspection`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/cloud_history_service.dart) enforces `draft.validate()` (rejects non-`inconclusive` official results or non-null `confidence`), uploads image bytes to private Supabase storage (`imageStorage` with SHA-256), writes metadata to Firebase RTDB `/visual_inspections` (and Firestore mirror), encodes experimental AI evidence in the `notes` field via [`InspectionAiEvidence`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/models/inspection_ai_evidence.dart) (`AQUASENSE_AI_V1`, 1,000-char max), and verifies any linked `PhMeasurementRecord` against RTDB `/measurement_history` via `canAssociateInspectionMeasurement` (same `createdBy`, `fishOrSessionId`, `ph`, `timestamp`, and source in `{'Manual Entry', 'ESP32 DevKit V1'}`).
- **Wrong-Part, Non-Fish & ROI Limitations:** No anatomical part or non-fish rejection model exists. [`FishRegionSelector`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/widgets/fish_region_selector.dart) ROI only feeds the 5 color/area descriptors (`meanHue`, `meanSaturation`, `meanValue`, `redFraction`, `usableFraction`) and framing preview; AI inference always receives the **full image**.

---

## 4. Model Preprocessing Compatibility Matrix Summary (Task 5)

| Property | Gills V3 (`MobileNetV2`) | Eyes V5 P1 & Scales V4 P1 (`EfficientNetB0`) | Safe to Reuse Gills Preprocessing? |
| --- | --- | --- | --- |
| Input tensor | `[1, 224, 224, 3]`, `float32`, RGB `[0, 255]` | `[1, 224, 224, 3]`, `float32`, RGB `[0, 255]` | Shape/dtype/range match, **but**: |
| Embedded normalization | `Rescaling(1/127.5, -1)` → `[-1, 1]` | `EfficientNetB0` internal `Rescaling(1/255)` + ImageNet mean/std | **NEVER** apply `x / 127.5 - 1` externally |
| Image decoding | `tf.io.decode_image` (replicated by `libjpeg-turbo 2.1.4 JDCT_IFAST`) | `PIL` (`Image.open`) | **NO** — non-gills uses Dart `img.JpegDecoder` in Flutter |
| EXIF orientation | **No EXIF transpose** (`orientation=1` forced) | **`exif_transpose=true`** (`img.bakeOrientation`) | **NO** — opposite EXIF policies |
| Resize kernel | `tf.image.resize` half-pixel bilinear (`aquasense_resize_rgb`) | **`PIL_BILINEAR`** | **NO** — PIL bilinear differs from TF half-pixel bilinear; parity unverified |
| Manifest contract | `GillsModelManifest` hardcoded to `aquasense_gills_v3` | No manifest or `model_registry.dart` parser | **NO** — generalized per-part manifest required |

---

## 5. Dataset & Independent Validation Gaps (Task 6)

1. **Independently Referenceable Bangus Specimens & Grouping:** All historical manifests mark `reference_label_verified = False` and `physical_specimen_verified = False`. New captures must assign physical specimen IDs (`fish_id`) before imaging so multiple angles/parts of one Bangus never leak across splits.
2. **Verified Freshness Labels & Paired Actual pH:** Reference labels must come from an independent sensory/laboratory protocol recorded at capture time—never inferred from model outputs, storage hours alone, or pH alone. Actual pH measurements (calibrated probe / ESP32 pH sensor) must be paired per specimen/session.
3. **Quality Reviews & ROI Annotation:** Complete pending visual reviews (`115/118` Eyes V5 val; `105/106` Scales V4 val) and standardize ROI cropping if training uses cropped anatomy.
4. **Class Balance & Spoiled/Moderate Representation:** Expand Gills `Moderate` samples (`7` val / `6` test is statistically fragile) and Scales `Spoiled` samples (`74` train / `29` val; `13.79%` Spoiled recall).
5. **Dual Capture Domains (Smartphone + ESP32-CAM):** Historical datasets are smartphone-heavy (`3072×4096`, `4000×3000`, `8000×6000`); independent validation must explicitly stratify **smartphone camera** vs. **ESP32-CAM** (`320×240` / `640×480` / `800×600`) performance.
6. **Wrong-Part & Non-Fish Rejection + Calibration + Reserved Test Lock:** Validate OOD/wrong-part rejection, apply post-hoc probability calibration (e.g., temperature scaling on validation only), and keep Eyes V5 (`134`) and Scales V4 (`106`) reserved test sets locked until validation screening passes.

---

## 6. Ordered Development Strategy (Task 8)

> **Principle:** Separate *engineering parity checks* (does Flutter compute the same tensor/logits as Python?) from *scientific model qualification* (is the model accurate, calibrated, and safe on independent Bangus?). Do **not** retrain on the same unverified historical datasets without resolving the underlying data/ROI/imbalance defects.

1. **Step 52-D — Independent Validation Preparation:** Finalize physical Bangus data collection protocol, specimen ID schema, objective reference freshness rubric, paired pH logging workflow, smartphone + ESP32-CAM capture checklist, and wrong-part/non-fish negative sample list.
2. **Step 52-E — Flutter Integration Preparation (Engineering Only):** Reconcile Gills V3 parity metadata (`gills_original_image_parity_test.dart` orientation string and multi-sample parity), generalize `model_registry.dart` for multi-part preprocessing contracts (EXIF policy, resize kernel, internal normalization, optional ROI crop), without enabling official classification or changing weights.
3. **Step 53 — Physical Bangus Validation & Field Capture:** Collect specimen-verified, pH-paired Bangus images across Fresh/Moderate/Spoiled for Gills, Eyes, and Skin/Scales on both smartphone and ESP32-CAM; unblock `AquaSense_Gills_V4_Improvement.ipynb` Cell 20; evaluate Gills V3 on the independent field set.
4. **Post-Step 53 Targeted Model Improvement (If Required by Step 53 Evidence):** Retrain only with newly collected/verified specimen-grouped data, completed quality/ROI crops, balanced Spoiled/Moderate representation, TF-aligned preprocessing (avoiding `PIL_BILINEAR` vs. TF drift), calibrated probabilities, and OOD/wrong-part rejection—keeping Phase 2 frozen or strongly regularized where unfreezing hurt macro F1. Lock validation thresholds before touching any reserved test set.
5. **Step 54 — Qualified TFLite Conversion:** Export only validation-qualified models to float32 TFLite, verify Keras-to-TFLite numerical parity (`<= 1e-4`), and generate SHA-256-locked manifests.
6. **Step 55 — Final Flutter AI Integration:** Update `assets/models/`, generalized `model_registry.dart`, preprocessing pipelines (including ROI cropping if trained on crops), and `ExperimentalFishModel` screening gates; run unit/widget/contract tests.
7. **Step 56 — Physical Smartphone & ESP32-CAM Testing:** Run end-to-end on-device Android parity (`flutter_litert`), camera + ESP32-CAM capture, paired pH/Firebase/Supabase persistence, and wrong-part/non-fish rejection tests before considering official classification sign-off.
