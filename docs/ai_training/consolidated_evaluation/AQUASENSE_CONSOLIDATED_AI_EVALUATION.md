# AquaSense Consolidated AI Model Evaluation (Step 52-B)

> **Status:** `EXPERIMENTAL_ONLY` | **Official Classification:** `DISABLED` | **Deployment Approval:** `NO` | **Independent Specimen Validation:** `PENDING`

## 1. Executive Summary

This report consolidates and reconciles the historical and experimental AI training, validation, and confidence-threshold screening evidence across all three AquaSense anatomical parts (**Gills**, **Eyes**, and **Skin/Scales**) from the archived Google Colab experimental backup packages in `docs/ai_training/experimental_backups/`, the executed notebooks in `docs/ai_training/experimental_notebooks/`, and the active Flutter integration artifacts in `assets/models/` and `docs/ai_integration/`.

### Leading Historical Results Verification

| Fish Part | Expected Leading Candidate | Expected Val Accuracy | Actual Verified Val Accuracy | Macro F1 | Val N | Status vs. Expectation |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| **Gills** | Gills V3 | 90.48% | **90.48%** (`0.904762`, 95/105) | 0.8336 | 105 | **MATCHED** (on Gills V4 quarantined val set; original V3 107-val was 90.65%, reserved 105-test was 91.43%) |
| **Eyes** | Eyes V5 Phase 1 | 81.36% | **81.36%** (`0.813559`, 96/118) | 0.8143 | 118 | **MATCHED** |
| **Skin/Scales** | Scales V4 Phase 1 | 69.81% | **69.81%** (`0.698113`, 74/106) | 0.6124 | 106 | **MATCHED** (note severe Spoiled recall collapse: 13.79%, 4/29; Scales V3 Phase 2 led Spoiled recall at 37.93%) |

### Confidence Screening Outcome Across All Three Workflows

Across **11,110** evaluated threshold configurations (**3,030** Gills, **4,040** Eyes [4,000 unique], and **4,040** Skin/Scales [4,000 unique]) against the safety & performance gate:

- Minimum coverage: `>= 0.70`
- Minimum accepted accuracy: `>= 0.95`
- Minimum effective class recall: `>= 0.60`
- Maximum `Spoiled` predicted as `Fresh`: `0`
- Maximum `Spoiled` predicted as `Moderate`: `0`

**Result:** **0 qualified configurations** across all three parts and all 11 evaluated model checkpoints (`qualified_configurations = 0`).

---

## 2. Dataset Partition & Screening Reconciliation

All three experimental notebooks operated on historical labels (`historical_labels_only = true`, `independent_validation_completed = false`) and kept the reserved test partitions strictly untouched (`reserved_test_evaluated = false`).

| Experiment | Total Historical Images | Quarantined | Train (Fresh / Mod / Spoiled) | Validation (Fresh / Mod / Spoiled) | Reserved Test (Fresh / Mod / Spoiled) | Class Imbalance Ratio (Train) |
| --- | ---: | ---: | --- | --- | --- | ---: |
| **Gills V4** (from V3 740) | 740 | 28 (3 / 2 / 23) | **502** (66 / 62 / 374) | **105** (14 / 7 / 84) | **105** (14 / 6 / 85) | ~6.03:1 (`Spoiled`/`Moderate`) |
| **Eyes V5** | 894 | 0 | **642** (213 / 225 / 204) | **118** (46 / 36 / 36) | **134** (53 / 50 / 31) | 1.1029:1 |
| **Skin/Scales V4** | 652 | 0 | **440** (103 / 263 / 74) | **106** (19 / 58 / 29) | **106** (25 / 51 / 30) | 3.5541:1 (`Moderate`/`Spoiled`) |

### Key Dataset Findings

1. **Gills V3 vs. Gills V4 Validation Set:** Historical Gills V3 originally used 528 train / 107 val / 105 reserved test images (`aquasense_gills_v3_model_manifest.json`). Gills V4 near-duplicate screening flagged 9 groups (28 images) across train/val for quarantine, leaving 502 train and 105 validation images. Only **7 Moderate** images exist in Gills V4 validation (and **6 Moderate** in reserved test), creating extreme granularity sensitivity (each Moderate image equals 14.29% Moderate recall in validation).
2. **Eyes V5 Quality Review:** 0 cross-split dHash candidates (dHash limit 4) and 0 missing/corrupted images were found in Eyes V5, but in `val_manifest.csv` 115 of 118 validation rows still have `review_status = PENDING` and `quality_decision = PENDING` (`3` are `REVIEWED` / `NEEDS_CROP`), and `reference_label_verified = False`, `physical_specimen_verified = False` for all rows.
3. **Skin/Scales V4 Quality & Imbalance:** 0 cross-split dHash candidates and 0 image integrity errors were found, but `quality_review_completed = false` (105 of 106 validation rows `PENDING` review/ROI) and training has a 3.5541:1 imbalance dominated by `Moderate` (263) with only 74 `Spoiled` images.

---

## 3. Consolidated Model Performance Comparison (Validation Splits)

Full machine-readable metrics are stored in [`aquasense_model_comparison.csv`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/consolidated_evaluation/aquasense_model_comparison.csv) and [`aquasense_consolidated_metrics.json`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/consolidated_evaluation/aquasense_consolidated_metrics.json).

| Fish Part | Model | Architecture | Val N | Correct / Total | Accuracy | Balanced Acc | Macro F1 | Fresh Recall | Mod Recall | Spoiled Recall | Spoiled→Fresh | Spoiled→Mod |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Gills** | **Gills V3** *(leader)* | MobileNetV2 | 105 | 95 / 105 | **90.48%** | 94.05% | 0.8336 | 92.86% | 100.00% | 89.29% | 2 | 7 |
| Gills | Gills V4 Phase 1 | MobileNetV2 | 105 | 79 / 105 | 75.24% | 68.25% | 0.5938 | 85.71% | 42.86% | 76.19% | 8 | 12 |
| Gills | Gills V4 Phase 2 | MobileNetV2 | 105 | 88 / 105 | 83.81% | 74.21% | 0.6885 | 78.57% | 57.14% | 86.90% | 3 | 8 |
| Eyes | Eyes V4 Phase 1 | MobileNetV2 (hist.) | 118 | 88 / 118 | 74.58% | 74.44% | 0.7430 | 76.09% | 88.89% | 58.33% | 3 | 12 |
| Eyes | Eyes V4 Phase 2 | MobileNetV2 (hist.) | 118 | 85 / 118 | 72.03% | 70.85% | 0.7093 | 84.78% | 69.44% | 58.33% | 3 | 12 |
| **Eyes** | **Eyes V5 Phase 1** *(leader)* | EfficientNetB0 | 118 | 96 / 118 | **81.36%** | 81.44% | 0.8143 | 80.43% | 94.44% | 69.44% | 2 | 9 |
| Eyes | Eyes V5 Phase 2 | EfficientNetB0 | 118 | 91 / 118 | 77.12% | 76.61% | 0.7671 | 82.61% | 77.78% | 69.44% | 2 | 9 |
| Scales | Scales V3 Phase 1 | MobileNetV2 (hist.) | 106 | 40 / 106 | 37.74% | 28.16% | 0.2549 | 0.00% | 53.45% | 31.03% | 0 | 20 |
| Scales | Scales V3 Phase 2 | MobileNetV2 (hist.) | 106 | 64 / 106 | 60.38% | 63.16% | 0.5826 | 89.47% | 62.07% | **37.93%** | 6 | 12 |
| **Scales** | **Scales V4 Phase 1** *(acc leader)* | EfficientNetB0 | 106 | 74 / 106 | **69.81%** | 64.88% | 0.6124 | 89.47% | 91.38% | **13.79%** | 2 | 23 |
| Scales | Scales V4 Phase 2 | EfficientNetB0 | 106 | 62 / 106 | 58.49% | 59.13% | 0.5713 | 89.47% | 67.24% | 20.69% | 1 | 22 |

> **Note on Gills V3 Reference Evaluation:** In `assets/models/aquasense_gills_v3_model_manifest.json` and `docs/ai_integration/reports/gills_v3_reserved_test_report.json` (executed prior to Step 52-B), Gills V3 additionally recorded `90.65%` accuracy (`0.8361` macro F1) on its original 107-image validation set and `91.43%` raw accuracy (`0.8444` macro F1; `100%` accepted accuracy at `85.71%` coverage with `0.85` threshold) on its 105-image reserved test set. No reserved test evaluation was performed for Gills V4, Eyes V4/V5, or Scales V3/V4.

---

## 4. Reconciled Confusion Matrices (`[Fresh, Moderate, Spoiled]` rows=true, cols=pred)

All 11 confusion matrices were recomputed from the archived per-image prediction CSVs (`*_comparison_predictions.csv`) and matched the archived JSON reports with zero discrepancies.

### 4.1 Gills (`N = 105`: Fresh=14, Moderate=7, Spoiled=84)

- **Gills V3:** `[[13, 0, 1], [0, 7, 0], [2, 7, 75]]` — 95/105 correct; 9 spoiled misclassified (2 as Fresh, 7 as Moderate).
- **Gills V4 Phase 1:** `[[12, 0, 2], [2, 3, 2], [8, 12, 64]]` — 79/105 correct; 20 spoiled misclassified (8 as Fresh, 12 as Moderate).
- **Gills V4 Phase 2:** `[[11, 1, 2], [1, 4, 2], [3, 8, 73]]` — 88/105 correct; 11 spoiled misclassified (3 as Fresh, 8 as Moderate).

### 4.2 Eyes (`N = 118`: Fresh=46, Moderate=36, Spoiled=36)

- **Eyes V4 Phase 1:** `[[35, 11, 0], [2, 32, 2], [3, 12, 21]]` — 88/118 correct; 15 spoiled misclassified (3 as Fresh, 12 as Moderate).
- **Eyes V4 Phase 2:** `[[39, 7, 0], [2, 25, 9], [3, 12, 21]]` — 85/118 correct; 15 spoiled misclassified (3 as Fresh, 12 as Moderate).
- **Eyes V5 Phase 1:** `[[37, 9, 0], [2, 34, 0], [2, 9, 25]]` — 96/118 correct; 11 spoiled misclassified (2 as Fresh, 9 as Moderate).
- **Eyes V5 Phase 2:** `[[38, 8, 0], [2, 28, 6], [2, 9, 25]]` — 91/118 correct; 11 spoiled misclassified (2 as Fresh, 9 as Moderate).

### 4.3 Skin/Scales (`N = 106`: Fresh=19, Moderate=58, Spoiled=29)

- **Scales V3 Phase 1:** `[[0, 17, 2], [1, 31, 26], [0, 20, 9]]` — 40/106 correct; 0 Fresh recall, 20 spoiled misclassified as Moderate.
- **Scales V3 Phase 2:** `[[17, 2, 0], [22, 36, 0], [6, 12, 11]]` — 64/106 correct; 18 spoiled misclassified (6 as Fresh, 12 as Moderate).
- **Scales V4 Phase 1:** `[[17, 2, 0], [3, 53, 2], [2, 23, 4]]` — 74/106 correct; **25 of 29 Spoiled images missed** (2 as Fresh, 23 as Moderate).
- **Scales V4 Phase 2:** `[[17, 2, 0], [4, 39, 15], [1, 22, 6]]` — 62/106 correct; 23 of 29 Spoiled images missed (1 as Fresh, 22 as Moderate).

---

## 5. Confidence Threshold Screening Analysis

Full screening summary metrics are stored in [`aquasense_confidence_screening_summary.csv`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/consolidated_evaluation/aquasense_confidence_screening_summary.csv).

### Why Zero Configurations Qualified

1. **Gills (3,030 configs; 0 qualified):**
   - **Gills V3** came closest: **176** class-specific threshold configurations achieved `coverage >= 0.70`, `accepted_accuracy >= 0.95` (reaching `100.00%` accepted accuracy on 88/105 images = `83.81%` coverage at thresholds `0.70 / 0.85 / 0.50`), and `0` critical errors (`spoiled_as_fresh = 0`, `spoiled_as_moderate = 0`). However, all 176 failed the `minimum_effective_class_recall >= 0.60` gate because `Moderate` recall stalled at `4/7 = 57.14%` (`< 60%`) — admitting a 5th Moderate sample required lowering the threshold enough to admit Spoiled-as-Moderate errors. At the `0.85` single threshold, Gills V3 achieved `75.24%` coverage (79/105), `100%` accepted accuracy, `0` critical errors, `21.43%` Fresh recall, and `57.14%` Moderate recall.
   - **Gills V4 Phase 1 & 2** had 0 configurations meeting `coverage >= 0.70` AND `accepted_accuracy >= 0.95` simultaneously.
2. **Eyes (4,040 rows / 4,000 unique configs; 0 qualified):**
   - Eyes V5 Phase 1 improved unthresholded validation accuracy from `74.58%` (Eyes V4 Phase 1) to `81.36%` and reduced critical Spoiled errors from 15 to 11.
   - However, **zero** configurations across all 4 Eyes models simultaneously achieved `coverage >= 0.70` and `0` critical errors (`configs_cov_ge_070_zero_critical = 0`), and **zero** achieved `coverage >= 0.70` and `accepted_accuracy >= 0.95` (`max accepted_accuracy @ coverage >= 0.70` was `90.36%` for Eyes V5 Phase 1 at `0.50 / 0.80 / 0.50`, which still had 2 `Spoiled→Fresh` and 3 `Spoiled→Moderate` errors).
   - At the `0.85` single threshold, Eyes V5 Phase 1 achieved `95.83%` accepted accuracy with only `40.68%` coverage (48/118), while Eyes V5 Phase 2 achieved `98.00%` accepted accuracy with `42.37%` coverage (50/118) and `0` critical errors.
3. **Skin/Scales (4,040 rows / 4,000 unique configs; 0 qualified):**
   - **Mathematically impossible to pass recall gate via thresholding alone:** Because confidence thresholding can only abstain (reject) predictions and cannot increase true-positive count, a model's unthresholded per-class recall is its absolute upper bound. None of the 4 Scales models reached 60% unthresholded Spoiled recall (`Scales V3 P1: 31.03%`, `Scales V3 P2: 37.93%`, `Scales V4 P1: 13.79%`, `Scales V4 P2: 20.69%`).
   - At the `0.85` single threshold, Scales V3 Phase 1 & Phase 2 accepted **0 of 106** images (`0.0%` coverage), Scales V4 Phase 1 accepted **5 of 106** (`4.72%` coverage), and Scales V4 Phase 2 accepted **8 of 106** (`7.55%` coverage).

---

## 6. Cross-Part Findings & Limitations

1. **Architecture Upgrade Helped Eyes & Overall Accuracy in Scales, Not Gills:** Switching Eyes (`V4→V5`) and Scales (`V3→V4`) to `EfficientNetB0` raised Phase 1 validation accuracy (+6.78 pts for Eyes, +9.43 pts for Scales vs. V3 Phase 2), whereas Phase 2 backbone unfreezing degraded validation accuracy and macro F1 in both Eyes V5 (`81.36% → 77.12%`) and Scales V4 (`69.81% → 58.49%`). For Gills V4 (`MobileNetV2`), removing 28 near-duplicate images left too few `Fresh` (66 train) and `Moderate` (62 train / 7 val) samples, causing Gills V4 to underperform Gills V3 (`83.81%` Phase 2 vs. `90.48%` V3).
2. **Severe Spoiled Detection Risk in Scales & Moderate Scarcity in Gills:** Skin/Scales models predominantly misclassify Spoiled fish as Moderate (23/29 in Scales V4 Phase 1), creating unacceptable food-safety risk. Gills models suffer from extreme `Moderate` scarcity (7 validation images, 6 test images).
3. **Unverified Historical Ground Truth & Incomplete Visual Review:** All three datasets rely on historical labels (`reference_label_verified = False`, `physical_specimen_verified = False`), uncalibrated raw softmax outputs, and lack ROI cropping at inference/training time for Eyes and Scales.
