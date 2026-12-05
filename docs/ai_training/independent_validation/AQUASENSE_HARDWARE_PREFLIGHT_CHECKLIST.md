# AquaSense Hardware Pre-Flight Testing Checklist (Step 52-F)

> **Target Hardware:** ESP32 pH Sensor Unit + ESP32-CAM OV2640 Module + Smartphone Camera  
> **Firmware:** `firmware/esp32_ph_sensor/esp32_ph_sensor.ino`  
> **Verification Tolerance:** `constexpr float VERIFY_TOLERANCE = 0.10f` (±0.10 pH)

---

## 1. ESP32 pH Sensor Hardware & Serial Setup

- [ ] **Physical Wiring Inspection:**
  - Analog pH probe connected to Pin 34 (`PH_PIN = 34`).
  - ADC attenuation configured to 11dB (`ADC_11db`).
  - Status LEDs connected to Pins 27 (Green/Fresh), 25 (Yellow/Moderate), 26 (Red/Spoiled).
- [ ] **Serial Monitor Connection:**
  - Connect ESP32 to PC via USB.
  - Open Arduino IDE Serial Monitor or terminal emulator at **115200 baud** (Newline line ending).
- [ ] **Inspect Saved NVS Calibration:**
  - Send `STATUS` command.
  - Verify stored 2-point calibration layout (`phcal21`) reports saved voltages:
    ```text
    NVS: READY | Calibration: SAVED
    pH 7: [voltage7] mV | pH 4: [voltage4] mV
    ```

> [!CAUTION]
> **NO RE-CALIBRATION OR NVS RESET:** Do **NOT** execute `CAL7`, `CAL4`, or `RESET` commands during preflight verification. `RESET` clears stored NVS calibration data. Routine preflight testing uses `VERIFY7` and `VERIFY4` commands only.

---

## 2. Buffer Verification Protocol (`VERIFY7` & `VERIFY4`)

Execute 2-point buffer verification before every testing session:

```mermaid
sequenceDiagram
    autonumber
    Operator->>ESP32: 1. Send 'STATUS' command
    ESP32-->>Operator: Confirm NVS phcal21 calibration loaded
    Operator->>pH Probe: 2. Submerge probe in fresh pH 7.00 buffer (25°C)
    Operator->>ESP32: 3. Wait for STABLE indicator, send 'VERIFY7'
    ESP32-->>Operator: Confirm Measured pH is within ±0.10 pH of 7.00
    Operator->>pH Probe: 4. Rinse with distilled water & blot dry
    Operator->>pH Probe: 5. Submerge probe in fresh pH 4.01 buffer (25°C)
    Operator->>ESP32: 6. Wait for STABLE indicator, send 'VERIFY4'
    ESP32-->>Operator: Confirm Measured pH is within ±0.10 pH of 4.01
```

- [ ] **pH 7.00 Buffer Verification (`VERIFY7`):**
  - Submerge probe in fresh pH 7.00 buffer solution at 25°C.
  - Wait 15–30 seconds for reading to stabilize (`STABLE` indicator in Serial log).
  - Issue `VERIFY7` command.
  - Confirm Serial output reports `Expected pH: 7 | Measured pH: [6.900 - 7.100] | Pass: TRUE`.
- [ ] **Rinse Probe:**
  - Rinse electrode thoroughly with distilled water and blot dry with a Kimwipe (do not rub).
- [ ] **pH 4.01 Buffer Verification (`VERIFY4`):**
  - Submerge probe in fresh pH 4.01 buffer solution at 25°C.
  - Wait 15–30 seconds for reading to stabilize.
  - Issue `VERIFY4` command.
  - Confirm Serial output reports `Expected pH: 4 | Measured pH: [3.910 - 4.110] | Pass: TRUE`.
- [ ] **Log Preflight Verification Status:**
  - Record `buffer_calibration_verified = TRUE` in `ph_measurements.csv` once both checks pass.

---

## 3. Sensor Diagnostics & Stability Testing

- [ ] **Diagnostic Snapshot Test (`TESTBUFFER7` / `TESTBUFFER4`):**
  - Issue `TESTBUFFER7` or `TESTBUFFER4` command to test diagnostic snapshot logging to RTDB path `/sensor_tests/{device_UID}`.
  - Verify diagnostic writes stay in `/sensor_tests` and do **NOT** enter `/measurement_history` or `/readings`.
- [ ] **Mode Guard Verification:**
  - Do **NOT** issue `FISH` or `LIVE` commands during preflight or calibration testing. `FISH` mode is reserved strictly for actual specimen testing after both buffer verification checks pass.

---

## 4. Multi-Camera Capture Setup

### 4.1 Smartphone Camera Preflight
- [ ] Clean smartphone camera lens with optical microfiber cloth.
- [ ] Set aspect ratio to 4:3 native resolution.
- [ ] Verify optical autofocus locks sharply at 10–20 cm macro distance.
- [ ] Verify zero portrait blur, OS beautification, or color filters are active.

### 4.2 ESP32-CAM Node Preflight
- [ ] Mount ESP32-CAM on rigid overhead bracket 15 cm above white matte tray.
- [ ] Verify Wi-Fi stream resolution set to SVGA (800x600) or UXGA (1600x1200) `PIXFORMAT_JPEG`.
- [ ] Verify 5500K LED diffuse illumination illuminates target without harsh specular glare.

### 4.3 Image SHA-256 Hashing Setup
- [ ] Verify local Python / PowerShell SHA-256 checksum tool is accessible to hash raw image captures immediately upon transfer.
