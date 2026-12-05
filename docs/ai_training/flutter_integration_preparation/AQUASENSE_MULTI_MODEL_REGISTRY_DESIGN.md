# AquaSense Multi-Model AI Registry Architectural Design (Step 52-F)

> **Scope:** Technical specification for extending the Flutter model registry ([`lib/services/ai/model_registry.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/model_registry.dart) and [`lib/models/experimental_ai.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/models/experimental_ai.dart)) to support multi-part models.

---

## 1. Registry Architecture Overview

The future AquaSense model registry routes incoming visual inspection requests to the appropriate model based on the selected anatomical part (`FishPart.gills`, `FishPart.eyes`, `FishPart.skinScales`) while validating asset SHA-256 integrity and model manifests.

```mermaid
classDiagram
    class ExperimentalFishModel {
        <<enumeration>>
        gills_v3
        eyes_v5_candidate
        scales_v4_candidate
        +FishPart part
        +String modelId
        +String filename
        +String expectedSha256
        +String version
        +String architecture
        +List~int~ inputShape
        +List~int~ outputShape
        +bool experimentalInferenceEnabled
        +bool modelAvailable
        +bool independentlyValidated
        +bool officialClassificationEnabled
        +double experimentalThreshold
        +String preprocessingContract
    }

    class ModelManifest {
        +String modelId
        +String modelVersion
        +String fishPart
        +String modelFilename
        +String modelSha256
        +int modelSizeBytes
        +bool classMappingVerified
        +Map classMapping
        +InputContract inputContract
        +OutputContract outputContract
        +ValidationStatus validationStatus
        +load(AssetBundle bundle)
        +parse(Object value)
    }

    ExperimentalFishModel --> ModelManifest : "validated by"
```

---

## 2. Model Registry Specification Matrix

| Attribute / Contract Field | **Gills V3** (Active) | **Eyes V5 Phase 1** (Candidate) | **Scales V4 Phase 1** (Candidate) |
| --- | --- | --- | --- |
| **Model ID (`model_id`)** | `aquasense_gills_v3` | `aquasense_eyes_v5_candidate` | `aquasense_scales_v4_candidate` |
| **Anatomical Part (`fish_part`)** | `gills` (`FishPart.gills`) | `eyes` (`FishPart.eyes`) | `skin_scales` (`FishPart.skinScales`) |
| **Model Version** | `3.0.0-experimental` | `5.1.0-experimental-candidate` | `4.1.0-experimental-candidate` |
| **Architecture** | MobileNetV2 | EfficientNetB0 | EfficientNetB0 |
| **Artifact Filename** | `aquasense_gills_v3_model.tflite` | `aquasense_eyes_v5_model.tflite` *(pending export)* | `aquasense_scales_v4_model.tflite` *(pending export)* |
| **Asset SHA-256 Digest** | `dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e` | `null` *(pending qualification & TFLite export)* | `null` *(pending qualification & TFLite export)* |
| **Input Shape & Dtype** | `[1, 224, 224, 3]`, `float32` | `[1, 224, 224, 3]`, `float32` | `[1, 224, 224, 3]`, `float32` |
| **Color Channel Order** | `RGB` | `RGB` | `RGB` |
| **Raw Pixel Input Range** | `[0.0, 255.0]` | `[0.0, 255.0]` | `[0.0, 255.0]` |
| **Embedded Normalization** | `true` (`x / 127.5 - 1`) | `true` *(embedded Keras EfficientNet scale=1/255)* | `true` *(embedded Keras EfficientNet scale=1/255)* |
| **External Normalization** | `false` | `false` | `false` |
| **Resize Method** | TensorFlow bilinear 224x224 | PIL Bilinear 224x224 *(parity test required)* | PIL Bilinear 224x224 *(parity test required)* |
| **EXIF Orientation Policy** | Upright input / No EXIF transpose | Upright EXIF transpose required | Upright EXIF transpose required |
| **Output Shape & Dtype** | `[1, 3]`, `float32` | `[1, 3]`, `float32` | `[1, 3]`, `float32` |
| **Output Activation** | `softmax` | `softmax` | `softmax` |
| **Output Class Mapping** | `0: Fresh, 1: Moderate, 2: Spoiled` | `0: Fresh, 1: Moderate, 2: Spoiled` | `0: Fresh, 1: Moderate, 2: Spoiled` |
| **Experimental Screening Status** | **PASSED in V3 reserved test** | **FAILED** (`0 / 4,040` qualified configs) | **FAILED** (`0 / 4,040` qualified configs) |
| **Screening Distinction** | Passed 0.85 threshold on original V3 test set; failed V4 screen due to Moderate scarcity | 0 of 4,040 threshold configs passed (11 critical Spoiled errors) | 0 of 4,040 threshold configs passed (13.79% Spoiled recall) |
| **Experimental Inference Enabled** | **`true`** (Android native CPU) | **`false`** | **`false`** |
| **Independent Specimen Validation** | `false` (`PENDING`) | `false` (`PENDING`) | `false` (`PENDING`) |
| **Official Classification Permission** | **`false`** | **`false`** | **`false`** |

---

## 3. Fallback, Error Handling, and Screening Safeguards

1. **Unqualified Model Handling:** If a model has `experimentalInferenceEnabled == false` (e.g., Eyes V5 or Scales V4), the registry refuses execution and returns `ExperimentalAiStatus.modelUnavailable` with `screeningReason = "Eyes/Scales model has not passed validation screening. Active inference is disabled."`.
2. **Checksum Mismatch Safeguard:** Before passing binary model bytes to LiteRT CPU interpreter, the registry verifies the asset SHA-256 hash against `expectedSha256`. If bytes fail digest verification, a `FormatException` is thrown and execution halts.
3. **Web Platform Refusal:** Web browser inference remains disabled (`ExperimentalAiStatus.runtimeUnavailable`). Web users receive an explicit diagnostic message directing them to an Android device.
4. **Unknown / Unverified Field Rules:** Unverified model properties (such as TFLite artifact SHA-256 for non-exported models) must remain `null`. Target CPU latencies ($\le 100\text{ ms}$) are recorded as unverified engineering objectives.
