#!/usr/bin/env python3
"""AquaSense Step 52-D.2 Offline Independent Validation Utility.

Validates the integrity, foreign-key relationships, schema compliance,
checksums, path safety, quality reviews, pH calibration alignment,
triplicate replicates, reference provenance, and specimen partition
grouping of Bangus dataset collection templates under `docs/ai_training/independent_validation/`.

Usage:
    python validate_independent_collection.py
    python validate_independent_collection.py --test
"""

import csv
import hashlib
import json
import os
import re
import sys
from pathlib import Path

REQUIRED_HEADERS = {
    "specimen_registry.csv": [
        "fish_id", "species", "supplier_source", "acquisition_timestamp",
        "storage_condition", "storage_temperature_celsius",
        "physical_specimen_verification_status", "notes"
    ],
    "measurement_sessions.csv": [
        "session_id", "fish_id", "assessment_timestamp", "location",
        "ambient_temperature_celsius", "ambient_humidity_percent",
        "assessor_primary", "session_verification_status", "notes"
    ],
    "ph_measurements.csv": [
        "ph_measurement_id", "session_id", "fish_id", "measurement_timestamp",
        "sensor_source", "device_id", "measurement_method", "ph_reading",
        "sample_temperature_celsius", "stabilization_seconds",
        "buffer_calibration_verified", "measurement_replicate_index",
        "is_valid_measurement", "notes"
    ],
    "independent_reference_assessments.csv": [
        "reference_assessment_id", "session_id", "fish_id", "assessment_timestamp",
        "assessor_id", "assessor_role", "gills_color_score", "gills_mucus_score",
        "gills_odor_score", "eyes_clarity_score", "eyes_shape_score",
        "scales_sheen_score", "scales_adhesion_score", "skin_elasticity_score",
        "sensory_qim_total_score", "gills_reference_label", "eyes_reference_label",
        "scales_reference_label", "overall_reference_label", "disagreement_resolved",
        "reference_verification_status", "notes"
    ],
    "image_capture_manifest.csv": [
        "image_id", "session_id", "fish_id", "capture_timestamp", "camera_source",
        "device_model", "fish_part", "original_filename", "relative_image_path",
        "image_sha256", "image_width_px", "image_height_px", "file_format",
        "lighting_condition", "focus_quality", "reflection_glare_level",
        "target_visibility", "background_type", "orientation",
        "dataset_partition", "notes"
    ],
    "image_quality_review.csv": [
        "review_id", "image_id", "reviewer_id", "review_timestamp",
        "quality_review_status", "roi_crop_required", "roi_coordinates_json",
        "lighting_acceptable", "focus_acceptable", "glare_acceptable",
        "target_part_verified", "rejection_reason", "notes"
    ],
    "negative_sample_manifest.csv": [
        "negative_sample_id", "session_id", "capture_timestamp", "camera_source",
        "negative_category", "description", "original_filename",
        "relative_image_path", "image_sha256", "expected_system_behavior",
        "quality_review_status", "notes"
    ]
}

ALLOWED_FRESHNESS = {"Fresh", "Moderate", "Spoiled", "Inconclusive"}
ALLOWED_SPECIES = {"Chanos chanos"}
ALLOWED_PARTS = {"GILLS", "EYES", "SCALES"}
ALLOWED_CAMERAS = {"SMARTPHONE", "ESP32_CAM"}
ALLOWED_SENSOR_SOURCES = {"ESP32_PH_SENSOR", "BENCHTOP_PH_METER", "PORTABLE_DIGITAL_PH_METER"}
ALLOWED_PH_METHODS = {"HOMOGENATE", "OPTIONAL_SURFACE_CONTACT"}
ALLOWED_PARTITIONS = {"PILOT_VAL", "EXPANDED_VAL", "RESERVED_TEST"}
ALLOWED_QUALITY_STATUSES = {"PENDING", "APPROVED", "REJECTED", "NEEDS_CROP"}
ISO_TIMESTAMP_REGEX = re.compile(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$")


def read_csv_data(file_path):
    """Read CSV file and return (headers, rows)."""
    if not os.path.exists(file_path):
        return None, []
    with open(file_path, "r", encoding="utf-8-sig", newline="") as f:
        reader = csv.reader(f)
        try:
            headers = next(reader)
        except StopIteration:
            return [], []
        # Filter out comment lines or empty rows
        rows = [row for row in reader if row and not (row[0] and row[0].strip().startswith("#"))]
        return headers, rows


def is_safe_relative_path(base_dir, relative_path_str):
    """Check if relative path stays safely inside base_dir without path traversal."""
    if not relative_path_str:
        return True
    try:
        base = Path(base_dir).resolve()
        target = (base / relative_path_str).resolve()
        return target.is_relative_to(base)
    except Exception:
        return False


def validate_dataset_in_memory(tables, config_data, base_path):
    """Core validator operating on loaded dataset tables."""
    errors = []
    warnings = []

    # 1. Verify JSON Config Parameters
    if config_data.get("target_species") != "Chanos chanos":
        errors.append(f"Invalid config target species: {config_data.get('target_species')}")
    if config_data.get("ph_calibration_type") != "2_POINT_BUFFER_VERIFICATION":
        errors.append(f"Invalid config pH calibration type: {config_data.get('ph_calibration_type')}")

    # Check for empty template status
    is_all_empty = True
    for fn, rows in tables.items():
        if rows:
            is_all_empty = False
            break

    if is_all_empty:
        return {
            "status": "TEMPLATE_VALID_PENDING",
            "errors": [],
            "warnings": warnings,
            "is_empty": True,
            "message": "TEMPLATE VALID — PHYSICAL DATA COLLECTION PENDING"
        }

    # 2. Primary & Foreign Key Collections
    specimens = set()
    sessions = set()
    images = set()
    reviews = set()
    ph_ids = set()
    ref_ids = set()
    neg_ids = set()

    specimen_partitions = {}  # fish_id -> set of partitions
    session_ph_replicates = {} # session_id -> list of replicate indices
    session_parts_captured = {} # session_id -> set of fish_parts captured

    # 3. Specimen Registry Validation
    for i, row in enumerate(tables.get("specimen_registry.csv", []), start=2):
        if len(row) < len(REQUIRED_HEADERS["specimen_registry.csv"]):
            errors.append(f"specimen_registry.csv L{i}: Insufficient columns")
            continue
        fish_id, species, supplier, acq_time, storage_cond, temp, ver_status, notes = row[:8]
        if not fish_id:
            errors.append(f"specimen_registry.csv L{i}: Empty fish_id")
            continue
        if fish_id in specimens:
            errors.append(f"specimen_registry.csv L{i}: Duplicate primary key fish_id '{fish_id}'")
        specimens.add(fish_id)

        if species not in ALLOWED_SPECIES:
            errors.append(f"specimen_registry.csv L{i}: Invalid species '{species}'. Must be 'Chanos chanos'")
        if acq_time and not ISO_TIMESTAMP_REGEX.match(acq_time):
            errors.append(f"specimen_registry.csv L{i}: Invalid ISO timestamp '{acq_time}'")
        if ver_status.upper() not in {"TRUE", "FALSE"}:
            errors.append(f"specimen_registry.csv L{i}: Invalid verification status '{ver_status}'")

    # 4. Measurement Sessions Validation
    for i, row in enumerate(tables.get("measurement_sessions.csv", []), start=2):
        if len(row) < len(REQUIRED_HEADERS["measurement_sessions.csv"]):
            errors.append(f"measurement_sessions.csv L{i}: Insufficient columns")
            continue
        session_id, fish_id, timestamp, location, amb_temp, amb_hum, assessor, ver_status, notes = row[:9]
        if not session_id:
            errors.append(f"measurement_sessions.csv L{i}: Empty session_id")
            continue
        if session_id in sessions:
            errors.append(f"measurement_sessions.csv L{i}: Duplicate primary key session_id '{session_id}'")
        sessions.add(session_id)

        if fish_id not in specimens:
            errors.append(f"measurement_sessions.csv L{i}: Foreign key error - fish_id '{fish_id}' not found in specimen_registry.csv")
        if timestamp and not ISO_TIMESTAMP_REGEX.match(timestamp):
            errors.append(f"measurement_sessions.csv L{i}: Invalid ISO timestamp '{timestamp}'")

    # 5. pH Measurements Validation
    for i, row in enumerate(tables.get("ph_measurements.csv", []), start=2):
        if len(row) < len(REQUIRED_HEADERS["ph_measurements.csv"]):
            errors.append(f"ph_measurements.csv L{i}: Insufficient columns")
            continue
        ph_id, session_id, fish_id, timestamp, source, dev_id, method, reading, s_temp, stab, calib_ver, rep_idx, is_valid, notes = row[:14]
        if not ph_id:
            errors.append(f"ph_measurements.csv L{i}: Empty ph_measurement_id")
            continue
        if ph_id in ph_ids:
            errors.append(f"ph_measurements.csv L{i}: Duplicate primary key ph_measurement_id '{ph_id}'")
        ph_ids.add(ph_id)

        if session_id not in sessions:
            errors.append(f"ph_measurements.csv L{i}: Foreign key error - session_id '{session_id}' not in measurement_sessions.csv")
        if fish_id not in specimens:
            errors.append(f"ph_measurements.csv L{i}: Foreign key error - fish_id '{fish_id}' not in specimen_registry.csv")
        if source not in ALLOWED_SENSOR_SOURCES:
            errors.append(f"ph_measurements.csv L{i}: Invalid sensor_source '{source}'")
        if method not in ALLOWED_PH_METHODS:
            errors.append(f"ph_measurements.csv L{i}: Invalid measurement_method '{method}'")

        if timestamp and not ISO_TIMESTAMP_REGEX.match(timestamp):
            errors.append(f"ph_measurements.csv L{i}: Invalid ISO timestamp '{timestamp}'")

        if rep_idx:
            try:
                r_num = int(rep_idx)
                session_ph_replicates.setdefault(session_id, []).append(r_num)
            except ValueError:
                errors.append(f"ph_measurements.csv L{i}: Non-integer replicate index '{rep_idx}'")

        if reading:
            try:
                val = float(reading)
            except ValueError:
                errors.append(f"ph_measurements.csv L{i}: Non-numeric pH reading '{reading}'")

    # Check for triplicate pH replicate completeness and duplicate replicate indices
    for sess_id, reps in session_ph_replicates.items():
        if len(reps) != len(set(reps)):
            errors.append(f"ph_measurements.csv session '{sess_id}': Duplicate replicate indices found: {reps}")
        elif set(reps) != {1, 2, 3}:
            errors.append(f"ph_measurements.csv session '{sess_id}': Incomplete triplicate replicate set (found replicates: {sorted(reps)}, expected {{1, 2, 3}})")

    # 6. Reference Assessments Validation
    for i, row in enumerate(tables.get("independent_reference_assessments.csv", []), start=2):
        if len(row) < len(REQUIRED_HEADERS["independent_reference_assessments.csv"]):
            errors.append(f"independent_reference_assessments.csv L{i}: Insufficient columns")
            continue
        ref_id, session_id, fish_id, timestamp, assessor, role, g_col, g_muc, g_od, e_cla, e_shp, s_shn, s_adh, s_ela, total_qim, g_lab, e_lab, s_lab, overall_lab, resolved, ver_status, notes = row[:22]
        if not ref_id:
            errors.append(f"independent_reference_assessments.csv L{i}: Empty reference_assessment_id")
            continue
        if ref_id in ref_ids:
            errors.append(f"independent_reference_assessments.csv L{i}: Duplicate primary key reference_assessment_id '{ref_id}'")
        ref_ids.add(ref_id)

        if session_id not in sessions:
            errors.append(f"independent_reference_assessments.csv L{i}: Foreign key error - session_id '{session_id}' not in measurement_sessions.csv")
        if fish_id not in specimens:
            errors.append(f"independent_reference_assessments.csv L{i}: Foreign key error - fish_id '{fish_id}' not in specimen_registry.csv")
        if overall_lab not in ALLOWED_FRESHNESS:
            errors.append(f"independent_reference_assessments.csv L{i}: Invalid overall freshness label '{overall_lab}'")

        if total_qim:
            try:
                score_val = int(total_qim)
                if score_val < 0 or score_val > 16:
                    errors.append(f"independent_reference_assessments.csv L{i}: Out-of-bounds QIM score {score_val} (must be 0-16)")
            except ValueError:
                errors.append(f"independent_reference_assessments.csv L{i}: Non-integer total QIM score '{total_qim}'")

        # Reference Provenance Checks
        if ver_status.upper() == "TRUE":
            if resolved.upper() != "TRUE":
                errors.append(f"independent_reference_assessments.csv L{i}: Unresolved panel disagreement cannot be marked verified")
            if not assessor:
                errors.append(f"independent_reference_assessments.csv L{i}: Verified reference missing required assessor_id")
            if not notes or "AQUASENSE" not in notes.upper():
                errors.append(f"independent_reference_assessments.csv L{i}: Verified reference missing required protocol approval reference in notes")

    # 7. Image Capture Manifest & Camera Completeness Check
    for i, row in enumerate(tables.get("image_capture_manifest.csv", []), start=2):
        if len(row) < len(REQUIRED_HEADERS["image_capture_manifest.csv"]):
            errors.append(f"image_capture_manifest.csv L{i}: Insufficient columns")
            continue
        img_id, session_id, fish_id, timestamp, cam_src, dev_model, part, orig_fn, rel_path, img_sha, w, h, fmt, light, focus, glare, vis, bg, orient, partition, notes = row[:21]
        if not img_id:
            errors.append(f"image_capture_manifest.csv L{i}: Empty image_id")
            continue
        if img_id in images:
            errors.append(f"image_capture_manifest.csv L{i}: Duplicate primary key image_id '{img_id}'")
        images.add(img_id)

        if session_id not in sessions:
            errors.append(f"image_capture_manifest.csv L{i}: Foreign key error - session_id '{session_id}' not in measurement_sessions.csv")
        if fish_id not in specimens:
            errors.append(f"image_capture_manifest.csv L{i}: Foreign key error - fish_id '{fish_id}' not in specimen_registry.csv")
        if part not in ALLOWED_PARTS:
            errors.append(f"image_capture_manifest.csv L{i}: Invalid fish_part '{part}'")
        else:
            session_parts_captured.setdefault(session_id, set()).add(part)

        if partition not in ALLOWED_PARTITIONS:
            errors.append(f"image_capture_manifest.csv L{i}: Invalid dataset partition '{partition}'")

        # Track partition grouping per fish_id to detect data leakage
        if fish_id and partition:
            specimen_partitions.setdefault(fish_id, set()).add(partition)

        # Path Traversal and File Existence Check
        if rel_path:
            if not is_safe_relative_path(base_path, rel_path):
                errors.append(f"image_capture_manifest.csv L{i}: Path traversal hazard in relative_image_path '{rel_path}'")
            elif base_path:
                full_img_path = base_path / rel_path
                if not full_img_path.exists():
                    errors.append(f"image_capture_manifest.csv L{i}: Referenced image file missing: '{rel_path}'")
                elif img_sha:
                    h_calc = hashlib.sha256(full_img_path.read_bytes()).hexdigest()
                    if h_calc.lower() != img_sha.lower():
                        errors.append(f"image_capture_manifest.csv L{i}: SHA-256 mismatch for '{rel_path}'. Found {h_calc}, expected {img_sha}")

    # Check that sessions with captures contain all 3 required parts (GILLS, EYES, SCALES)
    for sess_id, parts in session_parts_captured.items():
        missing_parts = ALLOWED_PARTS - parts
        if missing_parts:
            errors.append(f"image_capture_manifest.csv session '{sess_id}': Incomplete camera capture set (missing parts: {sorted(missing_parts)})")

    # Check for Cross-Partition Specimen Leakage
    for fish_id, parts in specimen_partitions.items():
        if len(parts) > 1:
            errors.append(f"CRITICAL DATA LEAKAGE: Specimen '{fish_id}' is split across multiple partitions: {sorted(parts)}")

    # 8. Image Quality Review Validation
    for i, row in enumerate(tables.get("image_quality_review.csv", []), start=2):
        if len(row) < len(REQUIRED_HEADERS["image_quality_review.csv"]):
            errors.append(f"image_quality_review.csv L{i}: Insufficient columns")
            continue
        rev_id, img_id, reviewer, rev_time, status, crop_req, roi_json, l_acc, f_acc, g_acc, part_ver, rej_reason, notes = row[:13]
        if not rev_id:
            errors.append(f"image_quality_review.csv L{i}: Empty review_id")
            continue
        if rev_id in reviews:
            errors.append(f"image_quality_review.csv L{i}: Duplicate primary key review_id '{rev_id}'")
        reviews.add(rev_id)

        if img_id not in images:
            errors.append(f"image_quality_review.csv L{i}: Foreign key error - image_id '{img_id}' not in image_capture_manifest.csv")
        if status not in ALLOWED_QUALITY_STATUSES:
            errors.append(f"image_quality_review.csv L{i}: Invalid quality_review_status '{status}'")
        if status == "REJECTED" and not rej_reason:
            warnings.append(f"image_quality_review.csv L{i}: Rejected review missing explicit rejection_reason")

    if errors:
        return {
            "status": "FAILED",
            "errors": errors,
            "warnings": warnings,
            "is_empty": False
        }

    return {
        "status": "PASSED",
        "errors": [],
        "warnings": warnings,
        "is_empty": False,
        "message": "DATASET INTEGRITY PASSED — PHYSICAL COLLECTION VALIDATED"
    }


def validate_dataset(base_dir):
    """Main dataset validator reading files from disk."""
    base_path = Path(base_dir)
    errors = []

    # Verify JSON Config
    config_file = base_path / "independent_validation_config.json"
    config_data = {}
    if not config_file.exists():
        errors.append(f"Missing config file: {config_file.name}")
    else:
        try:
            with open(config_file, "r", encoding="utf-8") as f:
                config_data = json.load(f)
        except Exception as e:
            errors.append(f"JSON parse error in {config_file.name}: {e}")

    # Read CSVs
    tables = {}
    for filename, expected_headers in REQUIRED_HEADERS.items():
        filepath = base_path / filename
        headers, rows = read_csv_data(filepath)
        if headers is None:
            errors.append(f"Missing required CSV template file: {filename}")
            continue
        if headers != expected_headers:
            errors.append(f"Header mismatch in {filename}:\n  Found:    {headers}\n  Expected: {expected_headers}")
        tables[filename] = rows

    if errors:
        return {
            "status": "FAILED",
            "errors": errors,
            "warnings": [],
            "is_empty": False
        }

    return validate_dataset_in_memory(tables, config_data, base_path)


def run_unit_tests():
    """Execute comprehensive targeted synthetic regression tests."""
    print("=== RUNNING OFFLINE VALIDATION UTILITY REGRESSION TESTS (STEP 52-D.2) ===")
    test_passed = True
    test_count = 0

    def record_test(name, result, detail=""):
        nonlocal test_passed, test_count
        test_count += 1
        status_str = "PASSED" if result else "FAILED"
        print(f"[TEST {test_count:02d}] {name}... {status_str} {detail}")
        if not result:
            test_passed = False

    # Test 1: Header Verification
    missing_headers = [k for k in REQUIRED_HEADERS if len(REQUIRED_HEADERS[k]) == 0]
    record_test("Required Headers Integrity Check", len(missing_headers) == 0)

    # Test 2: Blank Template Detection Check
    curr_dir = Path(__file__).parent
    res_blank = validate_dataset(curr_dir)
    record_test("Blank Template Detection Check", res_blank["status"] == "TEMPLATE_VALID_PENDING", f"({res_blank.get('message')})")

    # Config base for mock tests
    mock_cfg = {"target_species": "Chanos chanos", "ph_calibration_type": "2_POINT_BUFFER_VERIFICATION"}

    # Test 3: Missing pH Replicates Detection Test
    mock_tables_3 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [["SESS001", "FISH001", "2026-12-01T08:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""]],
        "ph_measurements.csv": [
            ["PH001", "SESS001", "FISH001", "2026-12-01T08:05:00Z", "ESP32_PH_SENSOR", "D1", "HOMOGENATE", "6.5", "24.0", "15", "TRUE", "1", "TRUE", ""],
            ["PH002", "SESS001", "FISH001", "2026-12-01T08:06:00Z", "ESP32_PH_SENSOR", "D1", "HOMOGENATE", "6.5", "24.0", "15", "TRUE", "2", "TRUE", ""]
            # Missing replicate 3
        ],
        "independent_reference_assessments.csv": [],
        "image_capture_manifest.csv": [],
        "image_quality_review.csv": [],
        "negative_sample_manifest.csv": []
    }
    res3 = validate_dataset_in_memory(mock_tables_3, mock_cfg, None)
    record_test("Incomplete Triplicate pH Replicates Test", any("Incomplete triplicate replicate set" in err for err in res3["errors"]))

    # Test 4: Duplicate pH Replicate Indices Test
    mock_tables_4 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [["SESS001", "FISH001", "2026-12-01T08:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""]],
        "ph_measurements.csv": [
            ["PH001", "SESS001", "FISH001", "2026-12-01T08:05:00Z", "ESP32_PH_SENSOR", "D1", "HOMOGENATE", "6.5", "24.0", "15", "TRUE", "1", "TRUE", ""],
            ["PH002", "SESS001", "FISH001", "2026-12-01T08:06:00Z", "ESP32_PH_SENSOR", "D1", "HOMOGENATE", "6.5", "24.0", "15", "TRUE", "1", "TRUE", ""]
            # Duplicate replicate 1
        ],
        "independent_reference_assessments.csv": [],
        "image_capture_manifest.csv": [],
        "image_quality_review.csv": [],
        "negative_sample_manifest.csv": []
    }
    res4 = validate_dataset_in_memory(mock_tables_4, mock_cfg, None)
    record_test("Duplicate pH Replicate Index Test", any("Duplicate replicate indices found" in err for err in res4["errors"]))

    # Test 5: Duplicate Primary Key Test
    mock_tables_5 = {
        "specimen_registry.csv": [
            ["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""],
            ["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]
        ],
        "measurement_sessions.csv": [], "ph_measurements.csv": [],
        "independent_reference_assessments.csv": [], "image_capture_manifest.csv": [],
        "image_quality_review.csv": [], "negative_sample_manifest.csv": []
    }
    res5 = validate_dataset_in_memory(mock_tables_5, mock_cfg, None)
    record_test("Duplicate Primary Key Identifier Test", any("Duplicate primary key fish_id" in err for err in res5["errors"]))

    # Test 6: Foreign Key Inconsistency Test
    mock_tables_6 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [["SESS001", "FISH999", "2026-12-01T08:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""]],
        "ph_measurements.csv": [], "independent_reference_assessments.csv": [],
        "image_capture_manifest.csv": [], "image_quality_review.csv": [], "negative_sample_manifest.csv": []
    }
    res6 = validate_dataset_in_memory(mock_tables_6, mock_cfg, None)
    record_test("Foreign Key Inconsistency Test", any("Foreign key error" in err for err in res6["errors"]))

    # Test 7: Invalid ISO Timestamp Test
    mock_tables_7 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "INVALID_DATE", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [], "ph_measurements.csv": [],
        "independent_reference_assessments.csv": [], "image_capture_manifest.csv": [],
        "image_quality_review.csv": [], "negative_sample_manifest.csv": []
    }
    res7 = validate_dataset_in_memory(mock_tables_7, mock_cfg, None)
    record_test("Invalid Timestamp Format Test", any("Invalid ISO timestamp" in err for err in res7["errors"]))

    # Test 8: Unverified Reference & Missing Protocol Approval Evidence Test
    mock_tables_8 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [["SESS001", "FISH001", "2026-12-01T08:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""]],
        "ph_measurements.csv": [],
        "independent_reference_assessments.csv": [
            ["REF001", "SESS001", "FISH001", "2026-12-01T08:10:00Z", "ASSESSOR_1", "EXPERT", "0", "0", "0", "0", "0", "0", "0", "0", "0", "Fresh", "Fresh", "Fresh", "Fresh", "TRUE", "TRUE", "No approval notes"]
            # Notes missing AQUASENSE protocol approval ID
        ],
        "image_capture_manifest.csv": [], "image_quality_review.csv": [], "negative_sample_manifest.csv": []
    }
    res8 = validate_dataset_in_memory(mock_tables_8, mock_cfg, None)
    record_test("Unverified Reference & Missing Protocol Approval Test", any("Verified reference missing required protocol approval" in err for err in res8["errors"]))

    # Test 9: Incomplete Camera Captures (Missing Fish Parts) Test
    mock_tables_9 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [["SESS001", "FISH001", "2026-12-01T08:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""]],
        "ph_measurements.csv": [], "independent_reference_assessments.csv": [],
        "image_capture_manifest.csv": [
            ["IMG001", "SESS001", "FISH001", "2026-12-01T08:15:00Z", "SMARTPHONE", "P7", "GILLS", "f1.jpg", "", "sha", "100", "100", "JPEG", "LAB", "SHARP", "NONE", "FULL", "MATTE", "LANDSCAPE", "PILOT_VAL", ""]
            # Missing EYES and SCALES
        ],
        "image_quality_review.csv": [], "negative_sample_manifest.csv": []
    }
    res9 = validate_dataset_in_memory(mock_tables_9, mock_cfg, None)
    record_test("Incomplete Camera Captures (Missing Parts) Test", any("Incomplete camera capture set" in err for err in res9["errors"]))

    # Test 10: Specimen Partition Leakage Detection Test
    mock_tables_10 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [
            ["SESS001", "FISH001", "2026-12-01T08:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""],
            ["SESS002", "FISH001", "2026-12-01T12:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""]
        ],
        "ph_measurements.csv": [], "independent_reference_assessments.csv": [],
        "image_capture_manifest.csv": [
            ["IMG001", "SESS001", "FISH001", "2026-12-01T08:15:00Z", "SMARTPHONE", "P7", "GILLS", "f1.jpg", "", "sha", "100", "100", "JPEG", "LAB", "SHARP", "NONE", "FULL", "MATTE", "LANDSCAPE", "PILOT_VAL", ""],
            ["IMG002", "SESS002", "FISH001", "2026-12-01T12:15:00Z", "SMARTPHONE", "P7", "GILLS", "f2.jpg", "", "sha", "100", "100", "JPEG", "LAB", "SHARP", "NONE", "FULL", "MATTE", "LANDSCAPE", "RESERVED_TEST", ""]
        ],
        "image_quality_review.csv": [], "negative_sample_manifest.csv": []
    }
    res10 = validate_dataset_in_memory(mock_tables_10, mock_cfg, None)
    record_test("Specimen Cross-Partition Leakage Test", any("CRITICAL DATA LEAKAGE" in err for err in res10["errors"]))

    # Test 11: Path Traversal Security Test
    safe = is_safe_relative_path(curr_dir, "../../secret_file.txt")
    record_test("Path Traversal Safety Test", not safe)

    # Test 12: QIM Out-of-Bounds Score Test (Max 16)
    mock_tables_12 = {
        "specimen_registry.csv": [["FISH001", "Chanos chanos", "Port", "2026-12-01T08:00:00Z", "ICED", "2.0", "TRUE", ""]],
        "measurement_sessions.csv": [["SESS001", "FISH001", "2026-12-01T08:00:00Z", "Lab", "24.0", "60.0", "A1", "TRUE", ""]],
        "ph_measurements.csv": [],
        "independent_reference_assessments.csv": [
            ["REF001", "SESS001", "FISH001", "2026-12-01T08:10:00Z", "A1", "EXPERT", "2", "2", "2", "2", "2", "2", "2", "2", "17", "Fresh", "Fresh", "Fresh", "Fresh", "TRUE", "TRUE", "AQUASENSE"]
            # QIM score 17 exceeds max 16
        ],
        "image_capture_manifest.csv": [], "image_quality_review.csv": [], "negative_sample_manifest.csv": []
    }
    res12 = validate_dataset_in_memory(mock_tables_12, mock_cfg, None)
    record_test("QIM Out-of-Bounds Score Detection Test", any("Out-of-bounds QIM score" in err for err in res12["errors"]))

    print("-" * 60)
    if test_passed:
        print("ALL 12 VALIDATION UTILITY REGRESSION TESTS PASSED SUCCESSFULLY!")
        return 0
    else:
        print("REGRESSION TESTS FAILED!")
        return 1


def main():
    if "--test" in sys.argv:
        sys.exit(run_unit_tests())

    target_dir = Path(__file__).parent
    res = validate_dataset(target_dir)

    print("============================================================")
    print("  AQUASENSE STEP 52-D.2 INDEPENDENT VALIDATION AUDIT RESULT  ")
    print("============================================================")

    if res["status"] == "TEMPLATE_VALID_PENDING":
        print(f"\n[RESULT] {res['message']}")
        print("Collection templates contain correct headers and metadata.")
        print("No physical measurements have been entered. Status: PENDING DATA COLLECTION.")
        sys.exit(0)
    elif res["status"] == "PASSED":
        print(f"\n[RESULT] {res['message']}")
        if res.get("warnings"):
            print("\n[WARNINGS]:")
            for w in res["warnings"]:
                print(f" - {w}")
        sys.exit(0)
    else:
        print("\n[RESULT] DATASET VALIDATION FAILED")
        print("\n[ERRORS]:")
        for err in res["errors"]:
            print(f" - {err}")
        if res.get("warnings"):
            print("\n[WARNINGS]:")
            for w in res["warnings"]:
                print(f" - {w}")
        sys.exit(1)


if __name__ == "__main__":
    main()
