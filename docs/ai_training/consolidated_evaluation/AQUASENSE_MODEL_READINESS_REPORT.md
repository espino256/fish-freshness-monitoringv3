# AquaSense Model Readiness Report (Step 52-B)

> **Overall Verdict:** `NO-GO` for Official Freshness Classification | **Gills V3:** `EXPERIMENTAL_ANDROID_ONLY` (`OFFICIAL_DISABLED`) | **Eyes & Skin/Scales:** `DISABLED_NOT_QUALIFIED`

## 1. Per-Part Readiness Matrix

| Fish Part | Best Experimental Checkpoint | Active Flutter Asset (`assets/models/`) | Flutter Inference Status | Official Classification | Primary Readiness Blockers |
| --- | --- | --- | --- | --- | --- |
| **Gills** | **Gills V3** (`90.48%` on V4 105-val; `91.43%` on V3 105-test; `0` qualified under V4 3,030-config screen) | [`aquasense_gills_v3_model.tflite`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/assets/models/aquasense_gills_v3_model.tflite) + [`aquasense_gills_v3_model_manifest.json`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/assets/models/aquasense_gills_v3_model_manifest.json) | **Experimental Only** (Android native CPU via `flutter_litert`; Web disabled; `>= 0.85` threshold) | **DISABLED** (always reports `Inconclusive` officially) | Only 7 Moderate val / 6 Moderate test images; unverified physical specimens; uncalibrated softmax; Flutter device runtime/preprocessing parity unverified (`flutter_runtime_verified = false`, `flutter_preprocessing_verified = false`); wrong-part/non-fish rejection unvalidated |
| **Eyes** | **Eyes V5 Phase 1** (`81.36%` val acc; `0.8143` macro F1; `0/4040` qualified configs; reserved test untouched) | [`aquasense_eyes_model.tflite`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/assets/models/aquasense_eyes_model.tflite) *(preserved legacy V4 asset)* | **DISABLED** (`experimentalInferenceEnabled == false`) | **DISABLED** | Failed confidence screening (`0` qualified); 11 critical Spoiled errors unthresholded (2 `Spoiled→Fresh`, 9 `Spoiled→Moderate`); 115/118 val images pending quality/ROI review; no TFLite export or parity for V5; no independent specimen validation |
| **Skin/Scales** | **Scales V4 Phase 1** (`69.81%` val acc, `13.79%` Spoiled recall) / **Scales V3 Phase 2** (`60.38%` val acc, `37.93%` Spoiled recall) | [`aquasense_scales_model.tflite`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/assets/models/aquasense_scales_model.tflite), [`aquasense_scales_finetuned_model.tflite`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/assets/models/aquasense_scales_finetuned_model.tflite) *(preserved legacy V3 assets)* | **DISABLED** (`experimentalInferenceEnabled == false`) | **DISABLED** | Failed confidence screening (`0` qualified); severe Spoiled recall failure (`13.79%–37.93% < 60%`); 3.55:1 class imbalance; 105/106 val images pending quality/ROI review; no TFLite export for V4; no independent specimen validation |
| **Whole-Fish / Legacy** | Unmapped legacy asset | [`fish_freshness_model.tflite`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/assets/models/fish_freshness_model.tflite) | **UNASSIGNED** (no part route) | **DISABLED** | No part route, no export manifest, no class mapping provenance |

---

## 2. Flutter AI Inference & Registry Inspection (Read-Only)

Inspection of the Flutter codebase confirms that all fail-closed safety gates are currently intact and properly enforced:

1. **Model Registry ([`experimental_ai.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/models/experimental_ai.dart)):**
   - `ExperimentalFishModel.experimentalInferenceEnabled` returns `true` **only** for `ExperimentalFishModel.gills` (`aquasense_gills_v3_model.tflite`, SHA-256 `dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e`).
   - `eyes`, `scales`, and `scalesFinetuned` have `experimentalInferenceEnabled == false`, `classNameForOutput` returning `null`, and `screeningReason` blocking execution (`"...model has not passed validation screening. Active inference is disabled."`).
   - `officialClassificationEnabled` is hardcoded to `false` across all models.
   - `ExperimentalAiResult.diagnosticReport(...)` explicitly outputs `'officialClassificationEnabled': false`, `'officialResult': 'Inconclusive'`, and `'officialInconclusiveReason': 'Independent freshness validation is pending.'`.
2. **Manifest Integrity Gate ([`model_registry.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/model_registry.dart)):**
   - `GillsModelManifest.load()` verifies the exact SHA-256 of `assets/models/aquasense_gills_v3_model_manifest.json` (`e59bd95075b9cb14ec324f362974ef881ce99e1cf386846056be996d849ef100`) and fails closed via `FormatException` if model ID, filename, SHA-256, size (`9,563,456` bytes), `[1,224,224,3]` float32 RGB `[0,255]` bilinear contract, embedded `x / 127.5 - 1` normalization, `0.85` threshold, `experimental_only: true`, or `official_classification_enabled: false` diverge.
3. **Inference Pipeline ([`ai_inference_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai_inference_service.dart), [`ai_runtime.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/ai_runtime.dart), [`ai_runtime_native.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/ai_runtime_native.dart), [`ai_runtime_web.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/ai_runtime_web.dart)):**
   - Serialized async queue prevents stale or concurrent runs from colliding.
   - `loadModelBytes()` re-verifies `model.experimentalInferenceEnabled`, `GillsModelManifest.load()`, and the `.tflite` binary SHA-256 before passing bytes to an isolated `flutter_litert` 4.2.0 CPU interpreter.
   - `ai_runtime_web.dart` explicitly refuses browser inference (`ExperimentalAiStatus.runtimeUnavailable`), returning an inconclusive message directing users to a supported Android device.
   - **Decoder/ROI Caveat Logged in Diagnostics:** `ai_inference_service.dart` logs `'imageDecoder': 'libjpeg-turbo 2.1.4, JDCT_IFAST, fancy chroma upsampling; no EXIF transpose'` for JPEG on native and `'inferenceImageRegion': 'Full image; manual ROI affects descriptors and framing preview only'`, consistent with `VisualInspectionService.orientationPolicyFor(FishPart.gills)`.
4. **Official Verdict Guard ([`freshness_interpreter.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/freshness_interpreter.dart)):**
   - `interpretExperimentalPrediction(...)` unconditionally returns `VisualFreshness.inconclusive` for official classification regardless of legacy user settings (`classMap`, `minConfidence`), preventing any unvalidated score from becoming an official freshness claim.

---

## 3. Readiness Gates Status Summary

| Gate | Gills V3 | Eyes V5 / V4 | Skin/Scales V4 / V3 |
| --- | --- | --- | --- |
| Historical Dataset Integrity & Split Separation | **PASSED** (740 V3 audited; 28 quarantined in V4) | **PASSED** (894 audited; 0 cross-split dHash leakage) | **PASSED** (652 audited; 0 cross-split dHash leakage) |
| Model Checkpoint & Archive Hash Provenance | **PASSED** (`aquasense_gills_v3_model.tflite` + manifest) | **PASSED** (`.keras` in V5 backup ZIP) | **PASSED** (`.keras` in V4 backup ZIP) |
| Confidence Threshold Screening Gate | **PASSED in V3 reserved test (0.85)** / **FAILED in V4 3,030-config screen (0 qualified)** | **FAILED** (`0 / 4,040` qualified) | **FAILED** (`0 / 4,040` qualified) |
| Keras-to-TFLite Export & Parity | **PASSED** (`max_abs_diff = 7.63e-6 <= 1e-4`) | **NOT PERFORMED** (V5 not exported to TFLite) | **NOT PERFORMED** (V4 not exported to TFLite) |
| Flutter Runtime & Preprocessing Device Parity | **PENDING** (`flutter_runtime_verified = false`) | **BLOCKED** | **BLOCKED** |
| Manual Image Quality & ROI Review | **INCOMPLETE** | **PENDING** (115/118 val pending) | **PENDING** (105/106 val pending) |
| Independent Specimen & Reference Validation | **FAILED / PENDING** | **FAILED / PENDING** | **FAILED / PENDING** |
| Wrong-Part & Non-Fish Rejection | **NOT VALIDATED** | **NOT VALIDATED** | **NOT VALIDATED** |
| Official Classification / Food Safety Certification | **DISABLED / NO** | **DISABLED / NO** | **DISABLED / NO** |
