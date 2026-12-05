# Wiring guide

## Verified board and firmware pins

The pH firmware targets ESP32 DevKit V1 ADC1 GPIO34, uses 12-bit reads with 11 dB attenuation, and samples an analog pH interface output. The repository does **not** identify the interface module, module power pin, output swing, divider values, or calibration buffer readings. A complete sensor wiring diagram cannot be specified safely from available evidence.

```mermaid
flowchart LR
  Sensor[Unknown pH interface module\nmodel/output voltage unverified]
  Condition[Level conditioning only if\nrequired by confirmed module specs]
  GPIO[ESP32 DevKit V1\nGPIO34 / ADC1]
  Sensor -. confirm output max first .-> Condition
  Condition -. only after voltage is verified safe .-> GPIO
```

Do not connect the analog output until its maximum voltage is confirmed. If its output can exceed the ESP32 ADC's safe input, use a designed divider or buffer based on the verified module and board specifications. The exact resistor values must be calculated from those specifications; none are supplied here.

The firmware's optional indicator outputs are GPIO27 (green), GPIO25 (yellow), and GPIO26 (red). LED current limiting and board availability must be checked before use. These pins do not establish pH calibration.

The AI Thinker camera pin mapping is selected in the active sketch through the existing `camera_pins.h`; no sensor wires connect to the camera board in this repository.

## Calibration procedure

1. Confirm pH interface output voltage is safe at the chosen ESP32 ADC input, including power-up and fault conditions.
2. Use fresh, traceable pH 7.00 and pH 4.00 buffer solutions and a suitable reference meter.
3. Rinse and blot the probe between buffers. Allow each reading to stabilize.
4. Record actual ADC measured volts `V7` in pH 7.00 and `V4` in pH 4.00. Do not use example or guessed values.
5. Calculate `slope = (7.00 - 4.00) / (V7 - V4)` and `offset = 7.00 - slope * V7`.
6. Enter the measured-derived coefficients into the ignored local firmware `secrets.h`, set `PH_CALIBRATION_CONFIRMED true`, and compare readings against the reference at both buffers and a third check buffer if available.
7. If readings drift, saturate, or disagree, disable the flag and diagnose the probe, wiring, temperature compensation, and interface module.

No calibration measurements were present in the repository, so no coefficients were added. Uncalibrated firmware intentionally does not publish pH values. Firebase telemetry currently does not carry a calibration-status field; the dashboard displays that limitation.
