# AquaSense V3.1 hardware acceptance

Status: **PENDING**. Execute on physical hardware only after production rule
deployment is separately approved. No flash or erase is necessary to test the
user's already uploaded V3.1. The read-only startup adjustment in this repository
has not been flashed. Do not run CAL7, CAL4 or RESET during acceptance.

1. Confirm wiring: DFRobot Gravity Analog pH V2 output to GPIO34, common ground,
   suitable power and ADC-safe voltage. Green/yellow/red outputs are GPIO27/25/26.
   Open serial at 115200, New Line. Use an authorized verified inspector/admin
   in Flutter and a dedicated `ph_device` Firebase identity on ESP32.
2. `STOP`, then `STATUS`. Confirm calibration is recovered from `aquasense/phcal21`,
   version 21, 12 bytes. Compare the printed actual values with the user's
   recovered 1536.52 mV (pH7) and 2064.78 mV (pH4). These are reference checks,
   never defaults to write. Missing calibration must block publishing.
3. `AUTH` if required; wait for Wi-Fi, UTC and `Firebase AUTH OK - device UID matched`.
   Authentication alone must not publish. STATUS should show cloud OFF.
   Do not record tokens, passwords or full authenticated URLs in evidence.
4. Rinse the probe, place in fresh pH7 buffer, `NEW`, wait for 10/10 stable samples,
   then `VERIFY7`. Record actual pH/voltage and PASS/FAIL (tolerance ±0.10 pH).
5. Rinse, use a separate fresh pH4 buffer portion, `NEW`, wait for stability,
   `VERIFY4`. `STATUS` must show both checks PASSED in this boot. Reboot resets
   verification flags; both checks must then be repeated. These checks establish
   preliminary buffer repeatability only.
6. For each medium, `STOP` before changing liquids, rinse the probe, use `NEW`,
   then arm the matching command:

   | Liquid | Local command | Flutter display filter |
   | --- | --- | --- |
   | Ordinary water | TESTWATER | WATER |
   | Fresh pH4 buffer | TESTBUFFER4 | BUFFER4 |
   | Fresh pH7 buffer | TESTBUFFER7 | BUFFER7 |

   Wait for an eligible stable sample window and the next publication interval.
   Verify serial `SENSOR TEST OK | HTTP/transport 200` or `204`. HTTP 401/403 is
   a failure to investigate in identity/claims/rules; never loosen access rules.
7. Read `/sensor_tests/{authenticated ESP32 UID}` using an authorized account.
   Verify exact nine fields: deviceId equals that UID, ph, actual adcRaw,
   measuredVoltage in **volts**, server timestamp in epoch milliseconds,
   selected medium, stable=true, mode=SENSOR_TEST, and extrapolated equals
   `(ph < 4 || ph > 7)`. A verified7 reading of 7.040 or verified4 of 3.995 is
   correctly flagged extrapolated despite passing the verification tolerance.
8. Open **Sensor Diagnostics** from the workspace header. Select the same UID
   and medium filter. Match the same Firebase snapshot timestamp and pH to the
   screen (pH shown to 3 decimals); mV must equal wire voltage ×1000. The local
   filter must not send any hardware command. Confirm the test-only banner,
   neutral pH gauge, stability at capture, extrapolation warning and live curve.
   Observe multiple **actual** updates. No synthetic/manual sample injection.
9. `STOP`. Allow any already-running HTTPS request to finish. Confirm no later
   publication occurs. After 30 seconds from the final snapshot's timestamp,
   the gauge must clear, state must become Stale, and any previous value must
   be explicitly identified as not current. The memory-only curve may remain.
10. Unplug Wi-Fi / disable network: Flutter must stop showing a live reading.
    Reconnect: an old snapshot must stay stale. ESP32 requires explicit test
    rearming after Wi-Fi loss; never silently resume fish or test publishing.
11. Select a second actual UID if available; previous reading/curve must clear.
    Select another medium; mismatched data must say Waiting. Sign out or revoke
    inspector/admin claims and refresh the token: access and listeners must
    clear. Verify consumer/vendor/unverified accounts cannot read diagnostics.
12. Run local `TESTLED` and `TESTPH`; visually inspect green/yellow/red and all
    OFF. They must disarm publishing and create no database write. Red under
    TESTPH is **simulated**. Flutter does not report verified illumination or
    infer physical LED state. There are no remote LED controls.
13. Compare fish data before/after all tests using read-only inspection:
    telemetry, readings, measurement_history, visual_inspections, analyses,
    Firestore mirrors and Supabase records must receive no test records.
    Never enable **FISH, LIVE or SAVE** while water/buffers are connected.

Record per-step PASSED/FAILED/BLOCKED/PENDING, actual timestamps, medium, pH,
ADC, mV, HTTP status, authenticated UID and matching Flutter display. No step is
passed merely because the firmware compiled or an emulator accepted a fixture.

## Remaining scientific validation

Real spoiled classification remains unavailable. Appropriate alkaline buffer
calibration and validation above pH7 are required, together with temperature
effects/compensation, probe condition, repeatability, uncertainty, drift and
matrix effects. Actual fish sampling must be compared against suitable reference
methods across species, storage conditions and spoilage stages. Experimental
pH/LED thresholds do not establish food safety. AI anatomy, class mapping and
accuracy restrictions remain in force; this integration does not validate them.
