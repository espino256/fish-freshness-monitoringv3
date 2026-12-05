# AquaSense Independent Reference Freshness Labeling Guidelines (Step 52-D.2)

> **Target Species:** Bangus (*Chanos chanos*)  
> **Methodology:** Proposed Quality Index Method (QIM) Sensory Observations + Multi-Assessor Panel Consensus  
> **Status:** `PROPOSED_RUBRIC_PENDING_ADVISER_APPROVAL`

---

## 1. Principles of Independent Reference Labeling & Provenance

> [!CAUTION]
> **PROHIBITION OF DERIVED/FABRICATED LABELS:** An independent reference freshness label (`Fresh`, `Moderate`, `Spoiled`) **MUST NEVER** be assigned based on:
> 1. AI model predictions or softmax confidence scores.
> 2. Storage duration alone (e.g., assuming 48 hours equals Spoiled without physical verification).
> 3. Single-sensor pH readings alone.
> 4. Single visual feature (e.g., gill color alone without inspecting mucus and odor).
> 5. Unvalidated sensory score formulas or internet search labels.

### 1.1 Reference Provenance Requirements
A `reference_verification_status = TRUE` flag alone **DOES NOT** establish scientific validity. To be verified as ground truth, every assessment record in `independent_reference_assessments.csv` **MUST** include:
1. Valid reference assessment ID (`reference_assessment_id`).
2. Approved protocol reference (`notes` or protocol ID, e.g., `AQUASENSE_QIM_BANGUS_V1.1`).
3. Assessor panel / researcher identifier (`assessor_id`) and professional role (`assessor_role`).
4. Dual-assessor panel consensus with resolved agreement (`disagreement_resolved = TRUE`).

If agreement is unresolved or protocol approval is missing, the record **MUST** remain `reference_verification_status = FALSE` and `overall_reference_label = Inconclusive`.

---

## 2. Proposed Quality Index Method (QIM) Sensory Observations

The proposed Quality Index Method assigns demerit points (0 to 2) for eight specific sensory parameters across anatomical regions. Lower total scores indicate higher freshness.

### 2.1 Gills Evaluation Scheme (Captured Intact Before Scalpel Incision)

| Attribute | Demerit Score | Description / Sensory Characteristic |
| --- | ---: | --- |
| **Gill Color** | 0 | Bright crimson / deep dark red, uniform |
| | 1 | Pinkish red / slight discoloration |
| | 2 | Pale pink, yellowish, brown, or grayish green |
| **Gill Mucus** | 0 | Clear, translucent, thin layer |
| | 1 | Slightly cloudy, moderately thick |
| | 2 | Opaque, thick, clotted, milky white/yellow |
| **Gill Odor** | 0 | Fresh sea-kelp / metallic clean odor |
| | 1 | Neutral, slightly stale, fishy odor |
| | 2 | Strong pungent sour, ammoniacal, or putrid odor |

### 2.2 Eyes Evaluation Scheme

| Attribute | Demerit Score | Description / Sensory Characteristic |
| --- | ---: | --- |
| **Cornea Clarity** | 0 | Crystal clear, bright, transparent |
| | 1 | Slightly hazy, dull, translucent |
| | 2 | Completely opaque, cloudy, milky white |
| **Eye Shape / Convexity** | 0 | Convex, bulging outward, firm lens |
| | 1 | Flat, level with orbit surface |
| | 2 | Sunken, concave, collapsed pupil |

### 2.3 Skin & Scales Evaluation Scheme

| Attribute | Demerit Score | Description / Sensory Characteristic |
| --- | ---: | --- |
| **Skin Sheen / Color** | 0 | High metallic silvery sheen, bright iridescent bloom |
| | 1 | Dull sheen, slight loss of iridescence |
| | 2 | Extremely dull, discolored, yellowish mucus film |
| **Scale Adhesion** | 0 | Scales firmly attached, intact, resistant to detachment |
| | 1 | Slightly loose, minor scale loss along belly |
| | 2 | Easily detached, widespread scale loss |
| **Skin Elasticity** | 0 | Firm, elastic, finger depression disappears instantly |
| | 1 | Moderately firm, slow recovery of depression |
| | 2 | Soft, flabby, finger impression remains permanently |

---

## 3. Sensory Score Aggregation & Approval Requirement

Total QIM Demerit Score ranges from **0 to 16 points** (8 attributes × 2 max points = 16 points max).

> [!IMPORTANT]
> **NO AUTOMATIC SCORE-TO-CATEGORY DERIVATION:** Fixed score range cutoffs have **NOT** been independently established or validated for Bangus in this study. Demerit scores are recorded as proposed research observations. Assessor panels must assign the consensus category (`Fresh`, `Moderate`, `Spoiled`, `Inconclusive`) based on comprehensive sensory evaluation and approved research adviser rubrics.

---

## 4. Multi-Assessor Panel Protocol & Disagreement Resolution

1. **Dual Independent Review:** Two trained assessors evaluate each fish specimen independently without conferring during scoring.
2. **Consensus Agreement:** If both assessors assign the same overall category (`Fresh`, `Moderate`, or `Spoiled`), the label is confirmed (`disagreement_resolved = TRUE`, `reference_verification_status = TRUE`).
3. **Minor Disagreement (Adjacent Categories):** If Assessor A assigns `Fresh` and Assessor B assigns `Moderate`, the panel re-inspects the specimen together. If consensus is reached, record agreed label and set `disagreement_resolved = TRUE`.
4. **Major Disagreement / Unresolved Dispute:** If Assessor A assigns `Fresh` and Assessor B assigns `Spoiled`, or consensus cannot be reached, assign `overall_reference_label = Inconclusive` and set `reference_verification_status = FALSE`.
5. **Criteria for Sample Exclusion:** Exclude specimens with physical trauma (e.g., torn gills from net harvest), severe freezer burn, or ambiguous species identity.

---

## 5. Record Header in `independent_reference_assessments.csv`

`reference_assessment_id,session_id,fish_id,assessment_timestamp,assessor_id,assessor_role,gills_color_score,gills_mucus_score,gills_odor_score,eyes_clarity_score,eyes_shape_score,scales_sheen_score,scales_adhesion_score,skin_elasticity_score,sensory_qim_total_score,gills_reference_label,eyes_reference_label,scales_reference_label,overall_reference_label,disagreement_resolved,reference_verification_status,notes`
