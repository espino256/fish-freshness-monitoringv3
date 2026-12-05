# AquaSense Validation Data Dictionary (Step 52-D.2)

> **Scope:** Field definitions, data types, key relationships, allowed enum values, and validation constraints for all Step 52-D.2 independent validation templates under `docs/ai_training/independent_validation/`.

---

## 1. Entity Relationship Diagram

```mermaid
erDiagram
    SPECIMEN_REGISTRY ||--o{ MEASUREMENT_SESSIONS : "has sessions"
    MEASUREMENT_SESSIONS ||--o{ PH_MEASUREMENTS : "contains pH readings"
    MEASUREMENT_SESSIONS ||--o{ INDEPENDENT_REFERENCE_ASSESSMENTS : "has QIM ratings"
    MEASUREMENT_SESSIONS ||--o{ IMAGE_CAPTURE_MANIFEST : "has image captures"
    IMAGE_CAPTURE_MANIFEST ||--o| IMAGE_QUALITY_REVIEW : "reviewed by"
    MEASUREMENT_SESSIONS ||--o{ NEGATIVE_SAMPLE_MANIFEST : "includes negative samples"
```

---

## 2. Table Schemas & Data Dictionaries

### 2.1 `specimen_registry.csv`
Primary record for each physical Bangus specimen.

| Field Name | Type | Required | Key | Allowed Values / Format | Description & Constraint |
| --- | --- | --- | --- | --- | --- |
| `fish_id` | String | Yes | PK | `FISH[0-9]{3,5}` | Unique specimen identifier (e.g., `FISH001`). |
| `species` | String | Yes | - | `Chanos chanos` | Must equal `Chanos chanos` for Bangus validation. |
| `supplier_source` | String | Yes | - | Free text | Acquisition market, farm, or port source. |
| `acquisition_timestamp` | String | Yes | - | ISO 8601 UTC (`YYYY-MM-DDTHH:MM:SSZ`) | Exact date/time specimen was acquired. |
| `storage_condition` | Enum | Yes | - | `ICED`, `REFRIGERATED`, `AMBIENT`, `FROZEN`, `OTHER` | Method of storage prior to testing. |
| `storage_temperature_celsius` | Float | Yes | - | `-20.0` to `40.0` | Storage ambient/ice temperature (°C). |
| `physical_specimen_verification_status` | Boolean | Yes | - | `TRUE`, `FALSE` | Set `TRUE` once specimen identity is verified by researcher. |
| `notes` | String | No | - | Free text | Additional specimen notes. |

---

### 2.2 `measurement_sessions.csv`
Tracks discrete evaluation timepoints for a specimen.

| Field Name | Type | Required | Key | Allowed Values / Format | Description & Constraint |
| --- | --- | --- | --- | --- | --- |
| `session_id` | String | Yes | PK | `SESS[0-9]{3,5}` | Unique measurement session ID. |
| `fish_id` | String | Yes | FK | Foreign key to `specimen_registry.csv` | Associated physical specimen ID. |
| `assessment_timestamp` | String | Yes | - | ISO 8601 UTC | Date/time session was conducted. |
| `location` | String | Yes | - | Free text | Testing laboratory or field location. |
| `ambient_temperature_celsius` | Float | Yes | - | `10.0` to `40.0` | Room/ambient air temperature (°C). |
| `ambient_humidity_percent` | Float | Yes | - | `0.0` to `100.0` | Ambient relative humidity (%). |
| `assessor_primary` | String | Yes | - | Free text | Primary researcher conducting session. |
| `session_verification_status` | Boolean | Yes | - | `TRUE`, `FALSE` | Set `TRUE` when session logging is complete. |
| `notes` | String | No | - | Free text | Session notes. |

---

### 2.3 `ph_measurements.csv`
Contains raw and calibrated pH readings.

| Field Name | Type | Required | Key | Allowed Values / Format | Description & Constraint |
| --- | --- | --- | --- | --- | --- |
| `ph_measurement_id` | String | Yes | PK | `PH[0-9]{3,5}` | Unique pH measurement ID. |
| `session_id` | String | Yes | FK | Foreign key to `measurement_sessions.csv` | Associated session ID. |
| `fish_id` | String | Yes | FK | Foreign key to `specimen_registry.csv` | Associated specimen ID. |
| `measurement_timestamp` | String | Yes | - | ISO 8601 UTC | Timestamp of pH reading. |
| `sensor_source` | Enum | Yes | - | `ESP32_PH_SENSOR`, `BENCHTOP_PH_METER`, `PORTABLE_DIGITAL_PH_METER` | Hardware device type used. |
| `device_id` | String | Yes | - | Free text | Hardware serial / device ID. |
| `measurement_method` | Enum | Yes | - | `HOMOGENATE`, `OPTIONAL_SURFACE_CONTACT` | Preparation method used. |
| `ph_reading` | Float | Yes | - | Valid float | Measured pH value. |
| `sample_temperature_celsius` | Float | Yes | - | `0.0` to `40.0` | Sample liquid temperature (°C). |
| `stabilization_seconds` | Integer | Yes | - | `1` to `120` | Time required for reading to stabilize. |
| `buffer_calibration_verified` | Boolean | Yes | - | `TRUE`, `FALSE` | `TRUE` if 2-point (pH 4.01 & 7.00; ±0.10 pH) calibration was verified. |
| `measurement_replicate_index` | Integer | Yes | - | `1`, `2`, `3` | Triplicate replicate index (1, 2, or 3). |
| `is_valid_measurement` | Boolean | Yes | - | `TRUE`, `FALSE` | Set `FALSE` if reading was unstable or invalid. |
| `notes` | String | No | - | Free text | Technical reading notes. |

---

### 2.4 `independent_reference_assessments.csv`
Contains QIM sensory evaluation ratings and consensus freshness labels.

| Field Name | Type | Required | Key | Allowed Values / Format | Description & Constraint |
| --- | --- | --- | --- | --- | --- |
| `reference_assessment_id` | String | Yes | PK | `REF[0-9]{3,5}` | Unique reference assessment ID. |
| `session_id` | String | Yes | FK | FK to `measurement_sessions.csv` | Associated session ID. |
| `fish_id` | String | Yes | FK | FK to `specimen_registry.csv` | Associated specimen ID. |
| `assessment_timestamp` | String | Yes | - | ISO 8601 UTC | Date/time of sensory rating. |
| `assessor_id` | String | Yes | - | Free text | Assessor panel code or name. |
| `assessor_role` | Enum | Yes | - | `FISHERIES_EXPERT`, `FOOD_SCIENTIST`, `TRAINED_PANELIST`, `RESEARCHER` | Professional qualification. |
| `gills_color_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for gill color. |
| `gills_mucus_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for gill mucus. |
| `gills_odor_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for gill odor. |
| `eyes_clarity_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for cornea clarity. |
| `eyes_shape_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for eye shape/convexity. |
| `scales_sheen_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for skin sheen. |
| `scales_adhesion_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for scale adhesion. |
| `skin_elasticity_score` | Integer | Yes | - | `0`, `1`, `2` | QIM score for skin elasticity. |
| `sensory_qim_total_score` | Integer | Yes | - | `0` to `16` | Sum of individual QIM scores (8 × 2 max = 16). |
| `gills_reference_label` | Enum | Yes | - | `Fresh`, `Moderate`, `Spoiled`, `Inconclusive` | Independent reference label for Gills. |
| `eyes_reference_label` | Enum | Yes | - | `Fresh`, `Moderate`, `Spoiled`, `Inconclusive` | Independent reference label for Eyes. |
| `scales_reference_label` | Enum | Yes | - | `Fresh`, `Moderate`, `Spoiled`, `Inconclusive` | Independent reference label for Scales. |
| `overall_reference_label` | Enum | Yes | - | `Fresh`, `Moderate`, `Spoiled`, `Inconclusive` | Overall verified freshness label. |
| `disagreement_resolved` | Boolean | Yes | - | `TRUE`, `FALSE` | Set `TRUE` if dual panel agreed. |
| `reference_verification_status` | Boolean | Yes | - | `TRUE`, `FALSE` | Set `TRUE` when reference label is verified. |
| `notes` | String | No | - | Free text | Sensory evaluation notes & Protocol Approval ID. |

---

### 2.5 `image_capture_manifest.csv`
Metadata manifest for all visual inspection images.

| Field Name | Type | Required | Key | Allowed Values / Format | Description & Constraint |
| --- | --- | --- | --- | --- | --- |
| `image_id` | String | Yes | PK | `IMG[0-9]{3,5}` | Unique image capture ID. |
| `session_id` | String | Yes | FK | FK to `measurement_sessions.csv` | Associated session ID. |
| `fish_id` | String | Yes | FK | FK to `specimen_registry.csv` | Associated specimen ID. |
| `capture_timestamp` | String | Yes | - | ISO 8601 UTC | Time image was captured. |
| `camera_source` | Enum | Yes | - | `SMARTPHONE`, `ESP32_CAM` | Camera device type. |
| `device_model` | String | Yes | - | Free text | Model name (e.g. `Pixel 7`, `OV2640`). |
| `fish_part` | Enum | Yes | - | `GILLS`, `EYES`, `SCALES` | Anatomical region captured. |
| `original_filename` | String | Yes | - | Free text | Original unedited camera filename. |
| `relative_image_path` | String | Yes | - | Relative file path | Path to local image file. |
| `image_sha256` | String | Yes | - | 64-char hex SHA-256 | Raw file SHA-256 checksum. |
| `image_width_px` | Integer | Yes | - | `> 0` | Image width in pixels. |
| `image_height_px` | Integer | Yes | - | `> 0` | Image height in pixels. |
| `file_format` | Enum | Yes | - | `JPEG`, `PNG` | File image format. |
| `lighting_condition` | Enum | Yes | - | `CONTROLLED_LAB`, `NATURAL_INDIRECT`, `DIRECT_SUNLIGHT`, `LOW_LIGHT`, `FLUORESCENT` | Ambient lighting condition. |
| `focus_quality` | Enum | Yes | - | `SHARP`, `ACCEPTABLE`, `BLURRY` | Optical focus assessment. |
| `reflection_glare_level` | Enum | Yes | - | `NONE`, `MINIMAL`, `SEVERE` | Specular reflection level. |
| `target_visibility` | Enum | Yes | - | `FULL_UNOBSTRUCTED`, `PARTIAL_OBSTRUCTED`, `POOR` | Target feature visibility. |
| `background_type` | Enum | Yes | - | `STANDARD_WHITE_MATTE`, `BLUE_TRAY`, `CUTTING_BOARD`, `FIELD_SURFACE` | Background surface. |
| `orientation` | Enum | Yes | - | `LANDSCAPE`, `PORTRAIT` | Image aspect orientation. |
| `dataset_partition` | Enum | Yes | - | `PILOT_VAL`, `EXPANDED_VAL`, `RESERVED_TEST` | Assigned partition split. |
| `notes` | String | No | - | Free text | Image capture notes. |

---

### 2.6 `image_quality_review.csv`
Quality control and manual ROI verification for image captures.

| Field Name | Type | Required | Key | Allowed Values / Format | Description & Constraint |
| --- | --- | --- | --- | --- | --- |
| `review_id` | String | Yes | PK | `REV[0-9]{3,5}` | Unique review record ID. |
| `image_id` | String | Yes | FK | FK to `image_capture_manifest.csv` | Reviewed image ID. |
| `reviewer_id` | String | Yes | - | Free text | Researcher conducting review. |
| `review_timestamp` | String | Yes | - | ISO 8601 UTC | Review completion timestamp. |
| `quality_review_status` | Enum | Yes | - | `PENDING`, `APPROVED`, `REJECTED`, `NEEDS_CROP` | Quality review decision. |
| `roi_crop_required` | Boolean | Yes | - | `TRUE`, `FALSE` | Set `TRUE` if manual cropping is needed. |
| `roi_coordinates_json` | String | No | - | Valid JSON | ROI coordinates (`{"x":..., "y":...}`). |
| `lighting_acceptable` | Boolean | Yes | - | `TRUE`, `FALSE` | Lighting review pass/fail. |
| `focus_acceptable` | Boolean | Yes | - | `TRUE`, `FALSE` | Focus review pass/fail. |
| `glare_acceptable` | Boolean | Yes | - | `TRUE`, `FALSE` | Glare review pass/fail. |
| `target_part_verified` | Boolean | Yes | - | `TRUE`, `FALSE` | Anatomical part match pass/fail. |
| `rejection_reason` | String | No | - | Free text | Reason if rejected. |
| `notes` | String | No | - | Free text | Quality review notes. |

---

### 2.7 `negative_sample_manifest.csv`
Tracks negative, invalid, and out-of-domain images for rejection testing.

| Field Name | Type | Required | Key | Allowed Values / Format | Description & Constraint |
| --- | --- | --- | --- | --- | --- |
| `negative_sample_id` | String | Yes | PK | `NEG[0-9]{3,5}` | Unique negative sample ID. |
| `session_id` | String | No | FK | FK to `measurement_sessions.csv` | Optional session link. |
| `capture_timestamp` | String | Yes | - | ISO 8601 UTC | Capture timestamp. |
| `camera_source` | Enum | Yes | - | `SMARTPHONE`, `ESP32_CAM` | Camera device type. |
| `negative_category` | Enum | Yes | - | `NON_FISH_OBJECT`, `EMPTY_BACKGROUND`, `WRONG_FISH_SPECIES`, `WRONG_FISH_PART`, `MULTIPLE_FISH`, `SEVERE_BLUR`, `SEVERE_GLARE`, `POOR_LIGHTING`, `OBSTRUCTED_TARGET` | Category of negative sample. |
| `description` | String | Yes | - | Free text | Detailed sample description. |
| `original_filename` | String | Yes | - | Free text | Original image filename. |
| `relative_image_path` | String | Yes | - | Relative path | Relative file path. |
| `image_sha256` | String | Yes | - | 64-char hex SHA-256 | Image SHA-256 checksum. |
| `expected_system_behavior` | Enum | Yes | - | `Inconclusive`, `REJECTED_OUT_OF_DOMAIN`, `REJECTED_LOW_QUALITY` | Expected model/system output. |
| `quality_review_status` | Enum | Yes | - | `PENDING`, `APPROVED`, `REJECTED` | Negative review status. |
| `notes` | String | No | - | Free text | Sample notes. |
