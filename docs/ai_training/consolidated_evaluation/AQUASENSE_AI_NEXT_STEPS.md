# AquaSense AI Next Steps (Post-Step 52-B Roadmap)

> **Guardrail:** Do **not** weaken the confidence screening gates (`coverage >= 0.70`, `accepted_accuracy >= 0.95`, `minimum_effective_class_recall >= 0.60`, `spoiled_as_fresh == 0`, `spoiled_as_moderate == 0`), do **not** evaluate reserved test sets for unapproved candidates, and do **not** enable official freshness classification before independent specimen validation passes.

## 1. Priority 1 — Independent Physical Specimen Collection & Reference Labeling

- **Gills V4 Field Capture Gate:** Resume the new-capture workflow in [`AquaSense_Gills_V4_Improvement.ipynb`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/experimental_notebooks/AquaSense_Gills_V4_Improvement.ipynb) (currently blocked at Cell 20: `AssertionError: Collect new independently referenceable field captures first`). Prioritize **Moderate** and **Fresh** gill specimens with verified physical fish IDs, timestamps, lighting/device metadata, and objective reference freshness protocols (currently `7` Moderate val and `6` Moderate test images are far too sparse).
- **Eyes & Skin/Scales Ground Truth:** Collect independent specimen-verified captures for Eyes and Skin/Scales to replace unverified historical labels (`reference_label_verified = False`, `physical_specimen_verified = False`).

## 2. Priority 2 — Complete Pending Quality Reviews & ROI Cropping

- **Eyes V5 (`115/118` val pending) & Scales V4 (`105/106` val pending):** Complete manual image quality review (`lighting_quality`, `reflection_or_glare`, `focus_quality`, `background_review`, `quality_decision`) and apply the approved normalized ROI bounding boxes (`roi_xmin..roi_ymax`) before retraining.
- **Flutter ROI Alignment:** Currently [`ai_inference_service.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai_inference_service.dart) passes the **full image** to inference (`'inferenceImageRegion': 'Full image; manual ROI affects descriptors and framing preview only'`). If future Eyes V5+ or Scales V4+ models are trained on ROI-cropped regions, Flutter preprocessing must apply the exact same ROI crop contract.

## 3. Priority 3 — Address Part-Specific Model Failures Before Reserved Test Evaluation

- **Skin/Scales (Critical Blocker):** Resolve the `3.55:1` training imbalance (only 74 `Spoiled` vs. 263 `Moderate`) and glare/background confounding so unthresholded `Spoiled` recall rises substantially above `60%` (currently `13.79%` in Scales V4 Phase 1 and `37.93%` in Scales V3 Phase 2).
- **Eyes (Moderate Blocker):** Improve `Spoiled` vs. `Moderate` separation (`Eyes V5 Phase 1` had `2 Spoiled→Fresh` and `9 Spoiled→Moderate` out of 36 `Spoiled` validation images) and perform temperature scaling / probability calibration before re-running confidence screening.
- **Avoid Destructive Phase 2 Unfreezing Without Validation Gain:** In both Eyes V5 (`81.36% → 77.12%`) and Scales V4 (`69.81% → 58.49%`), unfreezing top EfficientNetB0 layers reduced macro F1 and accuracy; keep frozen-backbone baselines or apply stronger regularization/augmentation only on verified, ROI-cropped data.

## 4. Priority 4 — Flutter Native Runtime Parity & Out-of-Domain Safety

- **Gills V3 Android Verification:** Execute on-device Android verification using real fish image fixtures to flip `flutter_runtime_verified` and `flutter_preprocessing_verified` from `false` to `true` in `aquasense_gills_v3_model_manifest.json` (currently only Keras-to-TFLite parity in Python is verified).
- **Wrong-Part & Non-Fish Rejection:** Build and validate an anatomical-part / out-of-distribution rejection gate so non-fish images or wrong-part uploads (e.g., eyes sent to gills model) cannot produce high-confidence experimental predictions.
- **Reserved Test Governance:** Keep the reserved test splits (`105` Gills V4, `134` Eyes V5, `106` Scales V4) locked until a new candidate passes all validation screening criteria and is formally frozen.
