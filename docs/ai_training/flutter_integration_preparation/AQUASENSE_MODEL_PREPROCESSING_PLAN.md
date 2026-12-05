# AquaSense Model Preprocessing & Tensor Contract Specification (Step 52-F)

> **Purpose:** Technical specification for input tensor preprocessing across distinct model architectures (MobileNetV2 vs. EfficientNetB0) in the Flutter AI pipeline ([`lib/services/visual_inspection_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/visual_inspection_service.dart) and [`lib/services/ai_inference_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai_inference_service.dart)).

---

## 1. Architectural Preprocessing Contracts

Both MobileNetV2 (Gills V3) and EfficientNetB0 (Eyes V5 / Scales V4) receive raw RGB float32 input tensors with pixel values in the range **`[0.0, 255.0]`**. External normalization (such as manually dividing by 127.5 or 255 before passing to the interpreter) **MUST NOT** be applied by the Flutter application because normalization is handled internally within the model graphs.

```mermaid
flowchart LR
    A["Raw Image Input (JPEG / PNG)"] --> B{"Orientation Contract"}
    B -->|Gills V3| C1["Upright Input / No EXIF Transpose"]
    B -->|Eyes V5 / Scales V4| C2["Upright EXIF Transpose Required"]
    
    C1 --> D1["TF Bilinear Resizing 224x224"]
    C2 --> D2["PIL Bilinear Resizing 224x224"]
    
    D1 --> E1["Input: Raw [0.0, 255.0] Float32\n(Embedded 'x / 127.5 - 1' Layer)"]
    D2 --> E2["Input: Raw [0.0, 255.0] Float32\n(Embedded Internal Rescaling scale=1/255)"]
    
    E1 --> F1["Gills V3 LiteRT Interpreter"]
    E2 --> F2["EfficientNetB0 LiteRT Interpreter"]
```

---

## 2. Preprocessing Specification Matrix

| Parameter / Contract | Gills V3 (MobileNetV2) | Eyes V5 Candidate (EfficientNetB0) | Scales V4 Candidate (EfficientNetB0) |
| --- | --- | --- | --- |
| **Input Tensor Shape** | `[1, 224, 224, 3]` | `[1, 224, 224, 3]` | `[1, 224, 224, 3]` |
| **Input Data Type** | `float32` | `float32` | `float32` |
| **Color Channel Order** | `RGB` | `RGB` | `RGB` |
| **Raw Input Pixel Range** | `[0.0, 255.0]` | `[0.0, 255.0]` | `[0.0, 255.0]` |
| **Model Graph Normalization** | **Embedded** MobileNetV2 layer (`x / 127.5 - 1`) | **Embedded** Keras EfficientNet rescaling (`scale = 1/255`) | **Embedded** Keras EfficientNet rescaling (`scale = 1/255`) |
| **External Normalization Required?** | **`FALSE`** | **`FALSE`** | **`FALSE`** |
| **Normalization Hazard** | Do NOT divide by 127.5 externally | **CRITICAL:** Do NOT apply MobileNetV2 `[-1, 1]` normalization externally | **CRITICAL:** Do NOT apply MobileNetV2 `[-1, 1]` normalization externally |
| **Resizing Algorithm** | TensorFlow bilinear half-pixel 224x224 | PIL Bilinear 224x224 | PIL Bilinear 224x224 |
| **Resizing Parity Note** | TensorFlow bilinear contract verified | PIL Bilinear and Flutter bilinear resizing are **NOT** assumed identical | PIL Bilinear and Flutter bilinear resizing are **NOT** assumed identical |
| **EXIF Orientation Policy** | Upright input / No EXIF transpose | Upright EXIF transpose required | Upright EXIF transpose required |
| **Performance Benchmark** | Target CPU latency $\le 100\text{ ms}$ *(unverified objective)* | Target CPU latency $\le 100\text{ ms}$ *(unverified objective)* | Target CPU latency $\le 100\text{ ms}$ *(unverified objective)* |

---

## 3. Image Decoding Contracts

### 3.1 Android Native CPU Decoding
- **JPEG Decoder:** Utilizes `libjpeg-turbo 2.1.4`, `JDCT_IFAST` DCT scaling, fancy chroma upsampling.
- **PNG Decoder:** Decodes PNG RGB uint8; 16-bit PNG uses high-byte scaling matching TensorFlow `decode_image`.
- **EXIF Transpose:** Flattened for Eyes/Scales candidates. Preserved without transpose for Gills V3 per original contract.

### 3.2 Web Platform Refusal
- Browser decoding is limited to UI preview. Web inference remains disabled (`ExperimentalAiStatus.runtimeUnavailable`).

---

## 4. Preprocessing Parity Test Requirements

1. **JPEG Decoding Parity Test:** Compare Flutter image decoder tensor output against Python `PIL.Image.open()` and `tf.io.decode_jpeg()` (`max_abs_diff <= 1e-3`).
2. **Resizing Parity Test:** Compare Flutter `copyResize` bilinear algorithm against Python `PIL.Image.BILINEAR` and TensorFlow `resize_images` (`max_abs_diff <= 1e-3`).
3. **EXIF Transpose Parity Test:** Verify rotated camera captures yield identical input tensors after orientation flattening.
