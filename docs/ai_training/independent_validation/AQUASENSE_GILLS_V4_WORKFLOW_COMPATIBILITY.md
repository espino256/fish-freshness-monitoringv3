# AquaSense Gills V4 Workflow Compatibility Mapping (Step 52-D.1)

> **Purpose:** Document how independently collected Bangus specimens, multi-camera images, sensor readings, and QIM reference ratings from Step 52-D.1 templates map into the existing Gills V4 research workflow (`tools/gills_v4_workflow.py`) without bypassing safety gates.

---

## 1. Gills V4 Workflow Gate Requirements

The Gills V4 preparation workflow (`tools/gills_v4_workflow.py`) enforces strict intake gates before any new physical capture can be ingested into a training/validation partition:

```python
REVIEW_COLUMNS = [
    'reviewed_label', 'physical_fish_id', 'capture_session_id', 'source_series_id',
    'species', 'lighting', 'device', 'capture_domain', 'capture_protocol',
    'gills_visible_verified', 'independent_label_verified', 'reference_protocol_id',
    'reference_evidence_id', 'reference_reviewer_id', 'reference_reviewed_at'
]
```

To pass the Gills V4 intake gate:
1. `independent_label_verified` must equal `TRUE` (derived from independent human/expert sensory ratings with dual-assessor panel consensus, not AI predictions or single sensor values).
2. `gills_visible_verified` must equal `TRUE` (derived from verified manual quality review).
3. `species` must strictly equal `Chanos chanos`.
4. `physical_fish_id` must group all images belonging to the same specimen into the same dataset partition (`min_groups_per_class` constraint).

---

## 2. Schema Mapping Matrix

| Gills V4 Intake Field (`tools/gills_v4_workflow.py`) | Step 52-D.1 Source Table | Source Column | Requirement & Transformation Rule |
| --- | --- | --- | --- |
| `physical_fish_id` | `specimen_registry.csv` | `fish_id` | Unique specimen identifier. Ensures specimen-level grouping. |
| `species` | `specimen_registry.csv` | `species` | Must equal `Chanos chanos`. |
| `capture_session_id` | `measurement_sessions.csv` | `session_id` | Associated measurement session. |
| `reviewed_label` | `independent_reference_assessments.csv` | `gills_reference_label` | Consensus QIM reference label (`Fresh`, `Moderate`, `Spoiled`). |
| `independent_label_verified` | `independent_reference_assessments.csv` | `reference_verification_status` | Must be `TRUE` (dual panel verified). |
| `reference_protocol_id` | `independent_reference_assessments.csv` | `notes` / Protocol ID | Set to `AQUASENSE_QIM_BANGUS_V1.1`. |
| `reference_evidence_id` | `independent_reference_assessments.csv` | `reference_assessment_id` | Foreign key to sensory assessment record. |
| `reference_reviewer_id` | `independent_reference_assessments.csv` | `assessor_id` | Assessor panel code or researcher ID. |
| `reference_reviewed_at` | `independent_reference_assessments.csv` | `assessment_timestamp` | ISO 8601 UTC timestamp of sensory rating. |
| `device` | `image_capture_manifest.csv` | `camera_source` / `device_model` | Camera model (e.g. `SMARTPHONE_MOBILE`, `ESP32_CAM_OV2640`). |
| `lighting` | `image_capture_manifest.csv` | `lighting_condition` | Environment light (e.g. `CONTROLLED_LAB_5500K`). |
| `gills_visible_verified` | `image_quality_review.csv` | `target_part_verified` & `quality_review_status` | Must be `TRUE` when status is `APPROVED`. |

---

## 3. Strict Safety Protection Rules

1. **Gate Integrity Preserved:** Ingestion into `gills_v4_workflow.py` remains blocked while data collection status is `PENDING`. No placeholder or synthetic data will be injected into training pipelines.
2. **Readiness Flags Intact:** Model qualification flags (`officialClassificationEnabled = false`) and ready-for-training flags remain disabled until physical data collection, quality audit, and offline validation pass completely.
3. **No Automatic Training:** Training cells in experimental notebooks (`AquaSense_Gills_V4_Improvement.ipynb`, etc.) are preserved without execution.
