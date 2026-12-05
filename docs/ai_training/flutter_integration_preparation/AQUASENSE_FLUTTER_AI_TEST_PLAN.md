# AquaSense Flutter AI Integration Test Plan

> **Scope:** Comprehensive test suite specifications for verifying multi-model AI inference, model registry routing, preprocessing tensor contracts, hardware stream integration, cloud persistence, and fail-closed safety guards in the Flutter codebase.

---

## 1. Test Architecture & Coverage Categories

The test plan spans four testing tiers:

```mermaid
pie title Test Suite Categories
    "Unit & Mock Tests (Synthetic Inputs)" : 45
    "Widget & Layout Tests (UI Interactivity)" : 25
    "Integration & Persistence Tests (Firebase/Supabase)" : 20
    "Physical Validation Tests (Requires Physical Fish)" : 10
```

---

## 2. Comprehensive Test Suite Specifications (18 Test Areas)

| Test ID | Area | Input Type | Description & Expected Outcome |
| --- | --- | --- | --- |
| **TEST-01** | Part-to-Model Routing | Synthetic | Verify `ExperimentalFishModel.forPart()` maps `gills` -> Gills V3, `eyes` -> Eyes V5, `skinScales` -> Scales V4. |
| **TEST-02** | Checksum Mismatch Rejection | Synthetic Bytes | Verify `GillsModelManifest.load()` throws `FormatException` if manifest bytes fail SHA-256 digest check (`manifestSha256`). |
| **TEST-03** | Missing Model Handling | Synthetic Request | Verify `AiInferenceService.analyze()` returns `ExperimentalAiStatus.modelUnavailable` when requesting disabled/unexported models. |
| **TEST-04** | Tensor Shape Mismatch Rejection | Synthetic Tensor | Verify runtime rejects input tensors whose dimensions deviate from `[1, 224, 224, 3]`. |
| **TEST-05** | Class Mapping Verification | Synthetic Output | Verify output index `0` maps to `Fresh`, `1` to `Moderate`, `2` to `Spoiled` when `classMappingVerified == true`. |
| **TEST-06** | Model-Specific Normalization | Synthetic Tensor | Verify MobileNetV2 receives raw RGB float32 `0–255` (embedded normalization) and EfficientNetB0 does NOT receive MobileNetV2 `[-1, 1]` normalization. |
| **TEST-07** | EXIF Orientation Parity | Rotated JPEG | Verify EXIF orientation tags (e.g. 90-degree portrait EXIF) are transposed to upright coordinate space prior to tensor generation. |
| **TEST-08** | Keras-to-TFLite Numerical Parity | Synthetic Tensor Set | Verify converted TFLite model output matches source `.keras` prediction (`max_abs_diff <= 1e-4`). |
| **TEST-09** | Android Native CPU Inference | Synthetic Image | Verify `AiRuntimeNative` executes float32 inference via `flutter_litert` 4.2.0 CPU interpreter on Android. |
| **TEST-10** | Web Inference Refusal | Chrome Browser | Verify `AiRuntimeWeb` explicitly refuses browser inference and returns `ExperimentalAiStatus.runtimeUnavailable`. |
| **TEST-11** | Low-Confidence Abstention | Synthetic Scores | Verify max softmax score `< 0.85` yields `experimentalPrediction = null` (`Inconclusive`). |
| **TEST-12** | Invalid Image Rejection | Blurry / Dark Image | Verify `VisualInspectionService.prepare()` flags `isImageUsable = false` and returns `ExperimentalAiStatus.qualityRejected`. |
| **TEST-13** | Stale Prediction Clearing | Request Switch | Verify selecting a new image or part immediately cancels in-flight inference and clears stale scores. |
| **TEST-14** | Camera Cancellation Handling | UI Interaction | Verify cancelling camera capture returns user gracefully to caller without throwing unhandled exceptions. |
| **TEST-15** | Fish-Part Switching Reactivity | UI Interaction | Verify switching from Gills to Eyes updates model details card and region framing selector dynamically. |
| **TEST-16** | History Persistence Mapping | Firestore Mock | Verify saved inspection records correctly persist `modelId`, `modelVersion`, `imageSha256`, and experimental scores. |
| **TEST-17** | Actual pH Measurement Link | Real/Mock Session | Verify visual inspection record references valid physical `phMeasurementId` from `ph_measurements.csv` / Firestore `/readings`. |
| **TEST-18** | Official Classification Safety Guard | Full Pipeline | Verify `interpretExperimentalPrediction()` unconditionally returns `VisualFreshness.inconclusive` for official classification. |

---

## 3. Synthetic vs. Physical Specimen Test Categorization

### 3.1 Tests Runnable with Synthetic Inputs (Automated CI Pipeline)
- **Tests 01 through 16 & Test 18** can be executed automatically in local Flutter unit/widget test environments (`flutter test`) using synthetic images, mock asset bundles, and memory-backed services without requiring physical fish specimens.

### 3.2 Tests Requiring Physical Specimens (Step 52-F Field Testing)
- **Test 17 (Actual pH Link)** and end-to-end physical validation require actual Bangus specimens, dual-panel QIM sensory ratings, calibrated ESP32 pH readings, and multi-camera captures following [`AQUASENSE_FIELD_TEST_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/independent_validation/AQUASENSE_FIELD_TEST_CHECKLIST.md).
