# AquaSense AI Artifact Integrity Report (Step 52-B)

## 1. Git Working Tree & `.gitignore` Protection

- **Experimental Backup Exclusion:** `.gitignore` line 81 contains `/docs/ai_training/experimental_backups/`.
- **Tracked Backup Check:** `git ls-files docs/ai_training/experimental_backups` returned **0 files** — no experimental backup `.zip` archives are tracked by Git.
- **Uncommitted Changes Preserved:** All pre-existing modified and untracked workspace files (Flutter app, firmware, tools, and existing docs) were left untouched. Step 52-B modifications are strictly confined to `docs/ai_training/consolidated_evaluation/`.

---

## 2. Experimental Backup ZIP Archives Verification

All three experimental backup archives in `docs/ai_training/experimental_backups/` passed `zipfile.ZipFile.testzip()` CRC verification (`None` bad members), path-traversal/symlink safety checks (`0` unsafe paths, `0` symlinks), and 100% `backup_manifest.json` byte-size and SHA-256 verification.

| Archive File | Size (bytes) | Archive SHA-256 | Entries | CRC `testzip()` | Safety Check | Manifest Entries | Manifest Mismatches |
| --- | ---: | --- | ---: | --- | --- | ---: | ---: |
| `AquaSense_Gills_V4_Experimental_20261130_124428_197524_BACKUP.zip` | 29,829,507 | `5770cb9be1d887367121e7330f681c9aae542aee21f54231fb12e74f72b5adfc` | 31 | **PASSED** | **PASSED** (0 unsafe, 0 symlinks) | 30 | **0** |
| `AquaSense_Eyes_V5_Experimental_20261130_134519_862402_BACKUP.zip` | 45,421,990 | `f8b650bca8b4ee66fdd4973c82423bae2779b7c3b098ec99269c1a75ee6aecaf` | 41 | **PASSED** | **PASSED** (0 unsafe, 0 symlinks) | 40 | **0** |
| `AquaSense_Scales_V4_Experimental_20261130_151637_270872_BACKUP.zip` | 47,516,618 | `cb9039e6481ce10b75fda118c9c7dbb0fa3dd4df0c401a866c370773a189f59a` | 49 | **PASSED** | **PASSED** (0 unsafe, 0 symlinks) | 48 | **0** |
| **Total** | **122,768,115** | — | **121** | **PASSED** | **PASSED** | **118** (+3 manifests) | **0** |

---

## 3. Model Checkpoint & Active Asset SHA-256 Reconciliation

### 3.1 Archived Keras Checkpoints (Verified Inside Backup ZIPs)

| Archive | Checkpoint Member | Size (bytes) | Actual SHA-256 | Cross-Report Match (`phase*_report.json`, comparison JSON, `backup_manifest.json`) |
| --- | --- | ---: | --- | --- |
| Gills V4 ZIP | `gills_v4_phase1_best.keras` | 11,616,552 | `5c4de659c968a5b92f787633522e70260ef7e12a562d0c88c34a2a5b2c4f2fad` | **MATCHED** |
| Gills V4 ZIP | `gills_v4_phase2_best.keras` | 21,174,691 | `9b64655e0301b7d8770c39d606fc18cca0e1a88b7bf7838ee2a62bb1cf2f3c68` | **MATCHED** |
| Eyes V5 ZIP | `eyes_v5_phase1_best.keras` | 19,037,640 | `47f6717d343d7bb6efaf4c1e67c5bec3a08029463959b5f204c21ff873341f09` | **MATCHED** |
| Eyes V5 ZIP | `eyes_v5_phase2_best.keras` | 30,905,330 | `6fba266da9ff573d8c9368859bf22f000a747387a420f3bab855766906360845` | **MATCHED** |
| Scales V4 ZIP | `scales_v4_phase1_best.keras` | 19,037,669 | `6254ff6194925dadd127c6ced92cf3540ebe2637015b0c1806dc4b3833fd4c80` | **MATCHED** |
| Scales V4 ZIP | `scales_v4_phase2_best.keras` | 30,905,359 | `0ab585dcad70326a41d6a767cfa257e9c50d118eda2a36ef81794884e7b83c4e` | **MATCHED** |

### 3.2 Referenced Historical Keras Checkpoints (Google Drive Provenance; Not Inside Backup ZIPs)

- **Gills V3 (`aquasense_gills_v3_phase1_best.keras`):** `e0f47d474b6ebe7b8a6bf6a6b829d034c32a4cb344066aee985f088f5c6dc67a` — matches `v3_v4_comparison_report.json`, `aquasense_gills_v3_model_manifest.json`, and `gills_v3_tflite_parity_report.json`.
- **Eyes V4 Phase 1 (`eyes_v4_phase1_best.keras`):** `2bde887d4e29d1f013b3eb4ecaf484d8f485cc6239dbf3d1895b8635f021e896` — matches `eyes_v4_v5_comparison_report.json` and `aquasense_final_screening_report.json`.
- **Eyes V4 Phase 2 (`eyes_v4_phase2_best.keras`):** `f6c8aeb9c774e984a639147115a362bb374c7bb5a537ce9b0fc8f03ec1e20cf8` — matches `eyes_v4_v5_comparison_report.json` and `aquasense_final_screening_report.json`.
- **Scales V3 Phase 1 (`scales_v3_phase1_best.keras`):** `9c5aae48a97e69f52ed04cf0152f2c3b1112f9166b926ab6f7f4d742660f2d82` — matches `scales_v3_v4_comparison_report.json` and `aquasense_final_screening_report.json`.
- **Scales V3 Phase 2 (`scales_v3_phase2_best.keras`):** `930ec19999f5acafa7b29e60b31ce7b41dac178bdf7e56557cb6741c902e3ae7` — matches `scales_v3_v4_comparison_report.json`, `scales_v3_phase2_reference_report.json`, and `aquasense_final_screening_report.json`.

### 3.3 Active Flutter Model Assets (`assets/models/`)

All shipped TFLite files and manifest remain unmodified and match `ExperimentalFishModel` in [`experimental_ai.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/models/experimental_ai.dart) and [`model_registry.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/ai/model_registry.dart):

| Asset File | Size (bytes) | Actual SHA-256 | Registry Status |
| --- | ---: | --- | --- |
| `aquasense_gills_v3_model.tflite` | 9,563,456 | `dd3356637c4511df8fc2c9c169307a06527862c1838a70dc54878690ccbeee2e` | **Active (Experimental Only)** |
| `aquasense_gills_v3_model_manifest.json` | 4,341 | `e59bd95075b9cb14ec324f362974ef881ce99e1cf386846056be996d849ef100` | **Verified Contract** |
| `aquasense_eyes_model.tflite` | 8,901,272 | `2c774dd79cfcd95e4d97a110e7eaaea6eb07306b01e9d97a0fc57f371792b5af` | **Disabled (Legacy V4)** |
| `aquasense_scales_model.tflite` | 8,901,916 | `2a5fbddbe50471aaac627eb2bcd4e87d690103bd02795dbaf7db08c4f05ee494` | **Disabled (Legacy V3)** |
| `aquasense_scales_finetuned_model.tflite` | 8,901,916 | `d1dcf791f02e38696e912e37a4e8a648ec6dc17a3fd8ba6685bd7e99304a5d7e` | **Disabled (Legacy V3 Candidate)** |
| `aquasense_gills_model.tflite` | 8,901,272 | `adfa10b697c409a7b1848945acef11b59d726bda15f8ed7e0d2d557a9e9225dd` | **Unregistered Legacy Asset** |
| `fish_freshness_model.tflite` | 9,542,724 | `c2f3f4aa6555bedc811d87d756441b3f49979e73620737392227308d41a5b44c` | **Unregistered Legacy Asset** |

---

## 4. Google Colab Notebook Validation

| Notebook | Size (bytes) | SHA-256 | Format / Cells | Executed Code Cells | Errors | Validation Summary |
| --- | ---: | --- | --- | ---: | ---: | --- |
| [`docs/ai_training/experimental_notebooks/AquaSense_Gills_V4_Improvement.ipynb`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/experimental_notebooks/AquaSense_Gills_V4_Improvement.ipynb) | 532,030 | `8da0a8ea6a85c077a56867ef987994cf72a498cd188e84070fd0ce280dceab4e` | nbformat 4.5; 38 cells (13 MD, 25 code) | 14 / 25 | 1 expected halt at Cell 20 | Cells 02–16 executed cleanly (audit, quarantine, V4 Phase 1/2 training, V3 comparison, 3,030-config screening, 31-file backup ZIP). Later field-capture cells (18–36) stopped at Cell 20 (`AssertionError: Collect new independently referenceable field captures first`). |
| [`docs/ai_training/experimental_notebooks/AquaSense_Eyes_V5_Improvement.ipynb`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/experimental_notebooks/AquaSense_Eyes_V5_Improvement.ipynb) | 2,219,866 | `2ba9fc45c92ea52c78a6e3c91c43203396e9053744fa75f3289e7d7fe260dc36` | nbformat 4.0; 10 code cells | 10 / 10 | 0 | All 10 steps executed cleanly (`ec=1..10`) through 41-file backup ZIP. |
| [`docs/ai_training/experimental_notebooks/AquaSense_Scales_V4_Improvement.ipynb`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/experimental_notebooks/AquaSense_Scales_V4_Improvement.ipynb) | 2,848,668 | `bb9de195b1c134fcf687b4ac63325375944d1e0c601006f6c6b6ed56b5cb0fb4` | nbformat 4.0; 10 code cells | 10 / 10 | 0 | All 10 steps executed cleanly (`ec=1..10`) through 49-file backup ZIP. |
| [`docs/ai_training/AquaSense_Gills_V4_Improvement.ipynb`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/AquaSense_Gills_V4_Improvement.ipynb) | 21,667 | `ad13c838ccd79e69e5bb91cf4cdd19783638ea52c69f0e6b006e45d3a41e6277` | nbformat 4.5; 26 cells (13 MD, 13 code) | 0 / 13 | 0 | Unexecuted clean template matching `gills_v4_preparation_integrity.json`. |
