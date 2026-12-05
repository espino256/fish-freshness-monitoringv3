# AquaSense Physical pH Measurement Protocol (Step 52-D.2)

> **Purpose:** Operational protocol for physical pH measurement of Bangus (*Chanos chanos*) muscle and surface tissue using the AquaSense ESP32 analog pH sensor and calibrated benchtop reference meters.

---

## 1. Sequence Rule & Safety Precautions

> [!IMPORTANT]
> **CAPTURE SEQUENCE RULE:** All original visual inspection images (Gills, Eyes, Skin/Scales) **MUST BE CAPTURED FIRST** on intact specimens before any scalpel incision, tissue homogenate extraction, or destructive sampling is performed.

> [!CAUTION]
> **FRAGILE GLASS ELECTRODE WARNING:** Standard laboratory pH combination probes utilize a delicate glass bulb sensing element. **DO NOT** insert fragile glass probes directly into intact, hard, or dense fish muscle tissue. Direct insertion will fracture the glass membrane, ruin the probe, and contaminate the specimen.

### 1.1 Primary Sample Preparation Method (1:10 Muscle Homogenate)
1. **Tissue Homogenate Extraction (Primary Standard Method):**
   - Excise 5.0 grams of dorsal muscle tissue (skinless) using a sterile scalpel *after* all visual captures are complete.
   - Homogenize with 45.0 mL of neutral distilled/deionized water (1:10 w/v dilution) in a clean glass beaker.
   - Stir gently for 60 seconds and allow suspended solids to settle.
   - Immerse pH bulb fully into liquid supernatant for measurement.
   - *Note:* Because this method is destructive, researchers must follow the approved sampling option (Option A cross-sectional or Option B terminal sampling).

### 1.2 Optional Surface Contact Method (Pending Adviser Approval)
- **Optional Longitudinal Surface Measurement:** Apply 0.5 mL neutral deionized water to the gill arch surface or lateral line skin. Gently rest a flat-surface ISFET or soft micro-combination electrode on the liquid layer without applying downward pressure.
- *Requirement:* Optional and subject to adviser approval. Do NOT perform surface contact pH testing unless a specialized flat-surface electrode has been verified and provided.

---

## 2. Firmware-Compatible 2-Point Buffer Verification Setup

### 2.1 Firmware Alignment (`VERIFY_TOLERANCE = 0.10f`)
The AquaSense ESP32 pH sensor firmware (`firmware/esp32_ph_sensor/esp32_ph_sensor.ino`) utilizes a **2-point calibration layout** stored in NVS under key `phcal21` (recording `voltage7` and `voltage4`). The actual firmware tolerance is `constexpr float VERIFY_TOLERANCE = 0.10f` (±0.10 pH).

```cpp
// Firmware Voltage-to-pH Transfer Function:
float ph = 7.0f - 3.0f * (mv - calibration.voltage7) / (calibration.voltage4 - calibration.voltage7);
```

> [!IMPORTANT]
> **DISTINCTION BETWEEN VERIFICATION AND RE-CALIBRATION:** Routine data collection requires **calibration verification** (`VERIFY7` and `VERIFY4` commands) to confirm reading accuracy. Both buffer checks must pass within **±0.10 pH**. Researchers **MUST NOT** execute `CAL7`, `CAL4`, or `RESET` commands during routine data intake, as these alter stored NVS calibration coefficients.

### 2.2 Calibration Verification Procedure
1. Verify 2-point buffer solutions (pH 4.01 and pH 7.00 @ 25°C ± 2°C).
2. Rinse electrode thoroughly with distilled water and blot dry with a lint-free wipe.
3. Immerse probe in pH 7.00 buffer. Issue `VERIFY7` command. Confirm reading is within **±0.10 pH** of 7.00.
4. Rinse probe and immerse in pH 4.01 buffer. Issue `VERIFY4` command. Confirm reading is within **±0.10 pH** of 4.01.
5. Record verification status (`buffer_calibration_verified = TRUE`) in `ph_measurements.csv`.

---

## 3. Calibrated Range, Extrapolation & Biological Interpretation

The sensor system distinguishes four distinct measurement domains:

1. **Firmware Calibrated Range (pH 4.0 to 7.0):** The primary calibrated domain established by pH 4.01 and pH 7.00 buffers.
2. **Extrapolated Readings (pH < 4.0 or pH > 7.0):** Readings outside 4.0–7.0 are calculated via linear extension and flagged in firmware telemetry as `extrapolated = true`.
3. **Measurement Validity (`is_valid_measurement = TRUE`):** Represents technical validity (stable reading within 15–30s, non-corrupted ADC voltage, passed buffer checks).
4. **Biological Freshness Interpretation:** pH values do **NOT** automatically classify freshness without reference ground truth. pH varies naturally by tissue type, post-mortem glycolytic state, and species. Biological freshness claims require independent QIM sensory panel verification.

---

## 4. Triplicate Measurement Procedure & Replicate Completeness

For every measurement session (`session_id`) requiring pH data, execute three consecutive replicate readings (`measurement_replicate_index = 1, 2, 3`):

1. **Rinse probe** thoroughly with distilled water and blot dry.
2. **Submerge probe** in prepared homogenate supernatant (or optional surface liquid).
3. **Wait 15–30 seconds** for reading to stabilize within ±0.02 pH.
4. **Record replicate entry** in `ph_measurements.csv` with exact timestamp, `measurement_method` (`HOMOGENATE` or `OPTIONAL_SURFACE_CONTACT`), temperature (°C), and stabilization seconds.
5. **Replicate Completeness Rule:** A session with pH measurements must contain complete replicates (1, 2, and 3). Missing replicates or duplicate replicate indices block dataset validation. Standard deviation across triplicates must not exceed 0.10 pH units.

---

## 5. Data Logging Template Header (`ph_measurements.csv`)

`ph_measurement_id,session_id,fish_id,measurement_timestamp,sensor_source,device_id,measurement_method,ph_reading,sample_temperature_celsius,stabilization_seconds,buffer_calibration_verified,measurement_replicate_index,is_valid_measurement,notes`
