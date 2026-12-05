# AquaSense V8 models (2026-12-02)

Assets: `assets/models/v8/{eyes,gills,scales}/` (registered in `pubspec.yaml`).
Wired in (2026-12-02): `ExperimentalFishModel.eyes` and `.scales` now use the V8 fp16 models (experimental, behind the 0.85 gate).
Gills keeps the screened Gills V3 model; the V8 gills model is shipped but not used. `scalesFinetuned` stays disabled.
Web: eyes/scales also run in the browser via flutter_litert's LiteRtInterpreter (LiteRT.js WASM, loaded from cdn.jsdelivr.net on first use; needs internet). The dynamic batch dimension is bound to 1 in memory (batch_one_model.dart). Verified in headless Chrome: LiteRT.js scores equal TFLite to 5 decimals. Gills stays Android-only (native decoder).
V8 inputs are first area-downscaled to 320×320 (matches training), then the existing bilinear 224 resize.
Code touched: lib/models/experimental_ai.dart, lib/services/ai/model_registry.dart (V8ModelMetadata, verifyModelManifest),
lib/services/ai/ai_runtime.dart, lib/services/ai_inference_service.dart, lib/services/visual_inspection_service.dart,
lib/services/ai/ai_runtime_web.dart, test/ai_inference_service_test.dart.

| Part | Primary (fp16) | SHA-256 | Fallback (int8 dynamic) | SHA-256 |
|---|---|---|---|---|
| Eyes | aquasense_eyes_v8_fp16.tflite | ba4e81d15ee449ef2d86925b10c0a616e0a197e4c2285b972ee1b589bef40c6c | aquasense_eyes_v8_int8_dynamic.tflite | 19be4efd8e618b302527c44f3cf5a832f3358ed7c033ee20500f19d53d5e4e21 |
| Gills | aquasense_gills_v8_fp16.tflite | f494d5deddd1c5093a9fc5c9e60a79f7bde5a073e3f6e27c43ccb46812bdb80e | aquasense_gills_v8_int8_dynamic.tflite | 1d962ae01ae3844b07cd7bc63ab24a415187967c3aefb85d84404f7237b38625 |
| Scales | aquasense_scales_v8_fp16.tflite | 803622686593145677bb5d695405be900de36e71131c8b1192a52019dac69914 | aquasense_scales_v8_int8_dynamic.tflite | cdf5b830f130c2de8c579f3952b47ac06da94ed27ac12089eb270895fdb350da |

## Tensor contract (verified, matches `checkTensorContract`)
- Input: float32 `[1,224,224,3]`, RGB, 0–255, bilinear 224×224. Normalization is inside the model (EfficientNetV2 `include_preprocessing=True`).
- Output: float32 `[1,3]` softmax, order Fresh, Moderate, Spoiled. Scales (run 20261202_132624) has temperature 1.4519 baked in; see each metadata.json.

## Validation status — 5-fold grouped cross-validation (run 20261202_132624)
- Backbone: EfficientNetV2-B0 (ImageNet); final models trained on all photos of each part.
- Distinct photos (near-duplicate copies grouped): Eyes 172 (Moderate only 3), Gills 106, Scales 216.
- Cross-validated (out-of-fold; no copy of a test photo is ever in training):

| Part | CV accuracy | Macro-F1 | Notes |
|---|---|---|---|
| Eyes | 96.56% | 0.94 | Moderate has only 3 distinct photos, so its score is unreliable |
| Gills | 90.68% | 0.81 | 95.4% accuracy at 84% coverage when low-confidence results are reported as Inconclusive |
| Scales | 65.54% | 0.61 | Photo-level (copies grouped) accuracy 82.9% |

- Scales and Gills models come from run `20261202_132624` (Drive `AquaSense_V8_SOTA/20261202_132624/`). Gills V8 is shipped but the app keeps the screened Gills V3 model.
- Scales is the weakest part; keep the app's 0.85 experimental gate in place.

`aquasense_classifier_v8_reference.dart` is a reference written for `tflite_flutter`; this app uses `flutter_litert`, so it is documentation only (not in `lib/`).
Training notebook: `AquaSense_V8_1_CV_Training.ipynb` (Colab, loydmenguis@gmail.com).
