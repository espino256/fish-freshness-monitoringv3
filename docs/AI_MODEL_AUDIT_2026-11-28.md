# AI model audit and readiness (2026-11-28)

## Finding

The `Unable to classify` result is intentional: the TFLite outputs are valid
three-element score distributions, but no authoritative export manifest links
the output indices to Fresh, Moderate, and Spoiled for the exact model hashes
shipped in this app. The notebooks state a training convention of
`FRESH=0, MODERATE=1, SPOILED=2`; this alone does not prove that every deployed
binary, especially the fine-tuned Scales candidate, came from those weights and
that export. The runtime does not set `classMappingVerified` to true.

Previously the result screen incorrectly rendered the maximum raw output (for
example, 67.5%) under “Confidence” and persisted it as confidence metadata even
while refusing to classify. It is now shown as “Unverified model output” and
“raw score”; `FreshnessVerdict.confidence` remains null in this state, so the
existing inspection persistence path stores no fabricated classification
confidence. AI Model settings no longer offer a user-selectable class order.
The old cutoff value is retained as inactive compatibility data and is clearly
identified as unvalidated.

## Inventory and pipeline

| Model | Intended route | Size (bytes) | SHA-256 |
| --- | --- | ---: | --- |
| `fish_freshness_model.tflite` | No part route assigned | 9,542,724 | `c2f3f4aa6555bedc811d87d756441b3f49979e73620737392227308d41a5b44c` |
| `aquasense_gills_model.tflite` | Gills | 8,901,272 | `adfa10b697c409a7b1848945acef11b59d726bda15f8ed7e0d2d557a9e9225dd` |
| `aquasense_eyes_model.tflite` | Eyes | 8,901,272 | `2c774dd79cfcd95e4d97a110e7eaaea6eb07306b01e9d97a0fc57f371792b5af` |
| `aquasense_scales_model.tflite` | Skin / Scales | 8,901,916 | `2a5fbddbe50471aaac627eb2bcd4e87d690103bd02795dbaf7db08c4f05ee494` |
| `aquasense_scales_finetuned_model.tflite` | Optional Skin / Scales candidate | 8,901,916 | `d1dcf791f02e38696e912e37a4e8a648ec6dc17a3fd8ba6685bd7e99304a5d7e` |

The four part-specific exports have float32 input `[1,224,224,3]` and output
`[1,3]`, with no tensor quantization and a final Softmax. Rescaling is embedded
in the graph (`x / 127.5 - 1`); the app supplies RGB float pixels in 0–255 and
must not normalize a second time. The app uses separate Gills, Eyes, and
Skin/Scales routes, clears prior results on image/part changes, and rejects
stale asynchronous results. These structural and numerical checks do not
establish scientific suitability, calibration, or classification accuracy.
The detailed structural and notebook findings are in
[`AI_MODEL_REQUIREMENTS.md`](AI_MODEL_REQUIREMENTS.md) and
[`EXPERIMENTAL_AI_INTEGRATION.md`](EXPERIMENTAL_AI_INTEGRATION.md).

## Evidence gaps and readiness

- **Mapping: BLOCKED.** Training code's class indices are documented, but no
  export manifest ties those indices to each shipped file hash.
- **Scientific validation: BLOCKED.** Existing notebook metrics are preliminary;
  the Gills test split has documented fish-level leakage. There is no accepted
  independent-fish test set, calibrated abstention threshold, or adequate
  wrong-part/non-fish validation evidence.
- **Recorded notebook metrics (not independently rerun):** Eyes test accuracy
  74.13% on 143 images; Gills test accuracy 72.93% on 133 images. Notebook
  class reports show weaker Moderate recall (Eyes 0.56, Gills 0.3571). The
  Scales validation best accuracy shown in the notebook is about 21.43%; no
  reliable independent Scales test result was identified. These results are
  not claims about current deployed binaries because there is no hash-linked
  export provenance; the Gills split also has fish-level leakage.
- **Data: NOT AVAILABLE locally.** Do not fabricate training/evaluation data or
  metrics. A researcher must provide source images, provenance, and trusted
  reference freshness labels.
- **Readiness: NO-GO** for user-facing Fresh/Moderate/Spoiled predictions.
  Diagnostic output display and safe abstention are permitted.
- **Retraining: NOT yet established as required.** First recover provenance and
  validate the exact exports. Retraining is required only if the exports cannot
  meet mapping, leakage-free performance, coverage, and calibration criteria.

## Google Colab next steps

1. Obtain a consented dataset and fish-level reference labels based on the
   research protocol. Keep a manifest with image path, fish/session ID, species,
   anatomical part, freshness label, acquisition conditions, source, and label
   provenance. Do not use filenames as fish IDs unless verified.
2. In Drive, create `AquaSenseFreshness/data/images/` and a CSV
   `AquaSenseFreshness/data/labels.csv` with columns `relative_path,fish_id,
   part,label,species,session_id,source`. Keep labels exactly `Fresh`,
   `Moderate`, `Spoiled`; store `part` as `gills`, `eyes`, or `scales`.
3. Upload these project notebooks to Colab, preserving originals:
   `docs/ai_training/AquaSense_WholeFish_Freshness_Training.ipynb` for training
   and `docs/ai_training/AquaSense_Model_Validation.ipynb` for final validation.
   Update only the Drive mount and dataset path cells to
   `/content/drive/MyDrive/AquaSenseFreshness`.
4. Execute the training notebook from top to bottom. Stop if the dataset audit
   reports missing/corrupt files, conflicting labels, duplicate leakage, or
   fish IDs spanning splits. Make train/validation/test splits by fish ID, and
   reserve the test split until model and thresholds are frozen. Run separate
   part-specific training/evaluation or prove that a shared model was trained
   for all parts.
5. Save class names and integer indices from the actual training loader. Before
   export, assert and print the exact ordered `class_names` and per-split fish
   IDs. Report test support, confusion matrix, per-class precision/recall/F1,
   confidence intervals, and performance by part/species/capture conditions.
   Select abstention thresholds from validation data only; report test results
   once after freezing the threshold.
6. Convert the selected checkpoint to TFLite using the same input dtype,
   dimensions, and embedded preprocessing used in Flutter. Export a labels file
   and JSON manifest containing class index mapping, part, checkpoint identity,
   data/split manifest hashes, preprocessing, metrics, conversion versions, and
   SHA-256 of the final `.tflite` binary. Recompute hashes after download.
7. Compare Keras and TFLite using the same held-out real image bytes and exact
   preprocessed tensor. Record image, tensor, model hashes, output vectors, and
   numerical tolerance. Run the matching real-image fixture through Flutter
   Web and Android runtime; this verifies parity, not scientific validity by
   itself.
8. Only after independent review, update the model catalogue with the exact
   hash-linked mapping and validated part route, confidence/abstention policy,
   and tests. Never set the verification flag solely from a filename or user
   setting.

The user must supply the actual labeled dataset and execute Colab cells. No
training or independent scientific validation was run as part of this local
code repair.

## Local software verification

- `flutter pub get`: **PASSED**.
- `flutter analyze`: **PASSED**, no issues found.
- `flutter test -r expanded`: **PASSED**, 165 tests.
- `flutter build web --release --dart-define-from-file=supabase/.env`:
  **PASSED**; fresh `build/web/index.html` generated.
- `flutter build apk --debug --dart-define-from-file=supabase/.env`:
  **PASSED**; fresh debug APK generated at
  `build/app/outputs/flutter-apk/app-debug.apk`.
- Real Android device inference, real fish fixture parity, Firebase emulator
  synchronization and physical hardware: **NOT RUN** as part of this audit.
