# AquaSense Keras-to-TFLite Conversion & Parity Audit Strategy

> **Purpose:** Step-by-step export, conversion, operator verification, and numerical parity workflow for converting candidate Keras models (`.keras`) from experimental backups into production TensorFlow Lite (`.tflite`) assets when/if they pass independent physical validation.

---

## 1. Conversion Workflow Strategy

```mermaid
flowchart TD
    A["1. Verify Backup ZIP & Checkpoint SHA-256"] --> B["2. Load Keras Model & Inspect Tensor Shapes"]
    B --> C["3. Execute Float32 TFLite Conversion (TFLiteConverter)"]
    C --> D["4. Inspect TFLite Operators & Schema (flatbuffers)"]
    D --> E["5. Keras-to-TFLite Numerical Parity Test (max_abs_diff <= 1e-4)"]
    E --> F["6. Android CPU Benchmark (Target Latency <= 100ms)"]
    F --> G["7. Generate SHA-256 Digest & Model Manifest JSON"]
    G --> H["8. Fail-Closed Gate: Require Independent Specimen Approval"]
```

> [!CAUTION]
> **NO CONVERSION DURING STEP 52-E:** This plan defines future conversion requirements only. No models were converted and no active `.tflite` assets were replaced during Step 52-E.

---

## 2. Step-by-Step Conversion Execution Protocol

### Step 1: Source Checkpoint Integrity Verification
- Extract candidate `.keras` checkpoint from verified backup ZIP:
  * Eyes V5: `eyes_v5_phase1_best.keras` in `AquaSense_Eyes_V5_Experimental_20261130_134519_862402_BACKUP.zip` (SHA-256: `f8b650bca8b4ee66fdd4973c82423bae2779b7c3b098ec99269c1a75ee6aecaf`).
  * Scales V4: `scales_v4_phase1_best.keras` in `AquaSense_Scales_V4_Experimental_20261130_151637_270872_BACKUP.zip` (SHA-256: `cb9039e6481ce10b75fda118c9c7dbb0fa3dd4df0c401a866c370773a189f59a`).
- Verify extraction checksum matches backup manifest.

### Step 2: Keras Model Inspection
- Load model in Python using `tf.keras.models.load_model()`.
- Confirm input tensor shape is `(None, 224, 224, 3)` with `float32` dtype.
- Confirm output tensor shape is `(None, 3)` with `softmax` activation.

### Step 3: Float32 TFLite Conversion
Execute conversion using standard TensorFlow Lite converter:

```python
import tensorflow as tf

model = tf.keras.models.load_model("eyes_v5_phase1_best.keras")
converter = tf.lite.TFLiteConverter.from_keras_model(model)
converter.optimizations = []  # Maintain float32 precision; no lossy quantization
tflite_model_bytes = converter.convert()

with open("aquasense_eyes_v5_model.tflite", "wb") as f:
    f.write(tflite_model_bytes)
```

### Step 4: Operator Compatibility Inspection
- Inspect generated `.tflite` binary using `inspect_tflite.py` or `flatc` flatbuffer tool.
- Confirm all operators belong to standard TensorFlow Lite operator set (e.g. `CONV_2D`, `DEPTHWISE_CONV_2D`, `ADD`, `MUL`, `RESCALE`, `SOFTMAX`).
- Confirm zero custom C++ operators exist that would fail mobile LiteRT CPU execution.

### Step 5: Keras-to-TFLite Numerical Parity Test
- Feed 100 representative validation input tensors into both Keras model (`model.predict()`) and TFLite Interpreter (`interpreter.invoke()`).
- Compute absolute elementwise score difference:
  $$\Delta_{\text{max}} = \max | y_{\text{Keras}} - y_{\text{TFLite}} |$$
- Requirement: $\Delta_{\text{max}} \le 1.0 \times 10^{-4}$.

### Step 6: Android CPU Performance Benchmark
- Deploy converted TFLite asset to benchmark device (e.g. Pixel 7 / Android mid-range device).
- Measure average 4-thread CPU inference latency over 50 iterations.
- Requirement: Latency $\le 100 \text{ ms}$ per image.

### Step 7: SHA-256 Generation & Manifest Construction
- Compute SHA-256 digest of converted `.tflite` asset.
- Construct JSON manifest (e.g., `aquasense_eyes_v5_model_manifest.json`) recording checksum, dimensions, class mapping, and qualification status.
