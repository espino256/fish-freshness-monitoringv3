# AquaSense Flutter AI Multi-Model Integration Strategy (Step 52-E)

> **Document Status:** `INTEGRATION_PLAN_PROPOSED`  
> **Official AI Classification Status:** `DISABLED` (`officialClassificationEnabled = false`)  
> **Target Species:** Bangus (*Chanos chanos*)  
> **Physical Validation Status:** `PENDING_ADVISER_APPROVAL` (Step 52-D.2 Complete)

---

## 1. Executive Summary & Purpose

Step 52-E defines a comprehensive, implementation-ready Flutter AI integration strategy for the AquaSense mobile application. It establishes the architectural blueprints for a multi-model AI registry capable of handling distinct visual models for **Gills**, **Eyes**, and **Skin/Scales**, while maintaining fail-closed safety guards.

This strategy accounts for the historical validation results and model architecture differences:
- **Gills V3:** MobileNetV2 architecture (`90.48%` validation accuracy; active experimental asset).
- **Eyes V5 Phase 1:** EfficientNetB0 architecture (`81.36%` validation accuracy; candidate backup asset).
- **Skin/Scales V4 Phase 1:** EfficientNetB0 architecture (`69.81%` validation accuracy; candidate backup asset).

> [!IMPORTANT]
> **NO PRODUCTION CODE MODIFICATION IN STEP 52-E:** This is an engineering preparation task only. No Flutter application source code, active TFLite models, or model qualification flags were modified. Official freshness classification remains strictly `DISABLED` (`VisualFreshness.inconclusive`) across all models until independent physical specimen validation passes.

---

## 2. Multi-Model System Architecture

```mermaid
flowchart TD
    subgraph Capture & Selection
        A["User / ESP32-CAM Capture"] --> B["Select Anatomical Part (Gills / Eyes / Skin-Scales)"]
    end

    subgraph Multi-Model Registry & Routing
        B --> C{"Model Registry Route"}
        C -->|Gills| D["Gills V3 Model (MobileNetV2)\n[ACTIVE EXPERIMENTAL]"]
        C -->|Eyes| E["Eyes V5 Model (EfficientNetB0)\n[DISABLED - PENDING QUALIFICATION]"]
        C -->|Skin/Scales| F["Scales V4 Model (EfficientNetB0)\n[DISABLED - PENDING QUALIFICATION]"]
    end

    subgraph Model-Specific Preprocessing
        D --> G["MobileNetV2 Contract\n[1,224,224,3] RGB Float32\nEmbedded x / 127.5 - 1"]
        E --> H["EfficientNetB0 Contract\n[1,224,224,3] RGB Float32\nRaw 0-255 RGB (No external norm)"]
        F --> I["EfficientNetB0 Contract\n[1,224,224,3] RGB Float32\nRaw 0-255 RGB (No external norm)"]
    end

    subgraph Inference & Output Presentation
        G --> J["LiteRT CPU Interpreter (Android Native)"]
        H -.->|Future Qualified| J
        I -.->|Future Qualified| J
        J --> K["Experimental Softmax Output [Fresh, Moderate, Spoiled]"]
        K --> L["Fail-Closed Safety Gate\n(Official Verdict = Inconclusive)"]
    end
```

---

## 3. Key Integration Pillars

### Pillar 1: Fail-Closed Safety Gate Preservation
- `officialClassificationEnabled` remains hardcoded to `false` across all models in [`lib/models/experimental_ai.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/models/experimental_ai.dart).
- `VisualFreshness.inconclusive` remains the only official classification verdict emitted by [`freshness_interpreter.dart`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/lib/services/freshness_interpreter.dart) regardless of raw model softmax output.

### Pillar 2: Architectural Model Preprocessing Differentiation
- **Gills V3 (MobileNetV2):** Utilizes embedded `x / 127.5 - 1` graph normalization. Preprocessing expects raw RGB `0–255` float32 tensors.
- **Eyes V5 & Scales V4 (EfficientNetB0):** EfficientNetB0 incorporates internal rescaling layers (`scale = 1/255`). Input tensors must receive raw `0–255` float32 RGB values without applying MobileNetV2 `[-1, 1]` normalization.

### Pillar 3: Multi-Source Inspection Workflow
- Standardizes visual input pipelines from Smartphone Camera, Gallery Selection, and ESP32-CAM Wi-Fi streams.
- Associates visual inspection evidence with actual physical pH measurements, session IDs, and device telemetry in Firestore and Supabase.

---

## 4. Phase 53 Implementation Roadmap

```mermaid
gantt
    title AquaSense AI Integration Roadmap
    dateFormat  YYYY-MM-DD
    section Preparation (Step 52-E)
    Multi-Model Architecture & Contracts :done, p1, 2026-12-01, 1d
    section Physical Validation (Step 52-F)
    Adviser Sign-Off & Specimen Collection :active, p2, 2026-12-05, 14d
    Independent QIM & pH Testing : p3, 2026-12-20, 14d
    section Model Qualification & Export (Step 53-A)
    Keras-to-TFLite Export & Parity Audit : p4, 2027-01-05, 7d
    Flutter Registry Implementation : p5, 2027-01-12, 7d
```

---

## 5. Document Index

- Multi-Model Registry Design: [`AQUASENSE_MULTI_MODEL_REGISTRY_DESIGN.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/flutter_integration_preparation/AQUASENSE_MULTI_MODEL_REGISTRY_DESIGN.md)
- Machine-Readable Contracts: [`aquasense_future_model_contracts.json`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/flutter_integration_preparation/aquasense_future_model_contracts.json)
- Preprocessing Specifications: [`AQUASENSE_MODEL_PREPROCESSING_PLAN.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/flutter_integration_preparation/AQUASENSE_MODEL_PREPROCESSING_PLAN.md)
- TFLite Export & Parity Plan: [`AQUASENSE_TFLITE_CONVERSION_PLAN.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/flutter_integration_preparation/AQUASENSE_TFLITE_CONVERSION_PLAN.md)
- Inspection Data Flow Design: [`AQUASENSE_AI_INSPECTION_DATA_FLOW.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/flutter_integration_preparation/AQUASENSE_AI_INSPECTION_DATA_FLOW.md)
- Flutter Testing Strategy: [`AQUASENSE_FLUTTER_AI_TEST_PLAN.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/flutter_integration_preparation/AQUASENSE_FLUTTER_AI_TEST_PLAN.md)
- Final Integration Checklist: [`AQUASENSE_FINAL_INTEGRATION_CHECKLIST.md`](file:///c:/Users/JohnL_HCK/Downloads/fish-freshness-monitoring-updated/fish-freshness-monitoring-main/docs/ai_training/flutter_integration_preparation/AQUASENSE_FINAL_INTEGRATION_CHECKLIST.md)
