# AquaSense Bangus Image Capture Checklist & Workflow

> **Purpose:** Practical standardization guide for acquiring high-quality macro visual inspection images of Bangus (*Chanos chanos*) using Smartphone cameras and ESP32-CAM IoT modules.

---

## 1. Camera Specifications & Achievable Quality Criteria

### 1.1 Smartphone Camera Criteria
- **Resolution:** Standard mobile resolution (e.g., 8MP to 12MP+), 4:3 or 1:1 ratio.
- **Focus Mode:** Optical autofocus with manual touch-to-focus on target anatomical region.
- **Lighting:** Diffuse white LED light or indirect daylight (avoid harsh direct flash).
- **Distance:** 10–20 cm macro distance, target anatomical feature filling at least 40% of frame.
- **Format:** Native unedited JPEG or PNG. Zero OS beautification, portrait blur, or recoloring filters.

### 1.2 ESP32-CAM (OV2640) Criteria
- **Resolution Config:** UXGA (1600x1200) or SVGA (800x600).
- **Format:** JPEG (`PIXFORMAT_JPEG`).
- **Placement:** Fixed rigid mount overhead or 45-degree angled bracket at 15 cm distance.
- **Illumination:** Onboard ESP32 diffuse LED flash or external fixed illumination.

---

## 2. Anatomical Part Capture Rules

### 2.1 Gills Capture Protocol (`fish_part = GILLS`)
1. Carefully lift the operculum (gill cover) using a clean plastic probe or gloved finger.
2. Expose primary gill filaments fully.
3. Ensure lighting illuminates inner gill arch without casting heavy shadows.
4. Focus sharply on central red filament region.
5. Capture 2–3 images per session.

### 2.2 Eyes Capture Protocol (`fish_part = EYES`)
1. Position fish flat on side with target eye perpendicular to camera axis.
2. Avoid specular glare or direct light reflections on cornea surface (< 20% reflection).
3. Capture complete eye orbit, cornea, pupil, and surrounding head tissue.
4. Focus sharply on lens and cornea.

### 2.3 Skin/Scales Capture Protocol (`fish_part = SCALES`)
1. Focus on mid-lateral line body segment between dorsal fin and lateral line.
2. Lay fish flat on non-reflective matte background.
3. Position light source at 45-degree angle to reveal scale texture and sheen.
4. Capture representative 10x10 cm surface area.

---

## 3. Environment & Background Controls

| Parameter | Standard Laboratory Condition | Realistic Field Condition Test |
| --- | --- | --- |
| **Background Surface** | Standard White/Blue Matte Acrylic Tray | Market Stainless Steel / Cutting Board |
| **Lighting Source** | 5500K CRI 95+ LED Panel (Diffuse) | Ambient Fluorescent / Natural Sunlight |
| **Glare Control** | Off-axis lighting (< 20% glare) | Unfiltered ambient light |
| **Orientation** | Horizontal head-left alignment | Variable angle |

---

## 4. Pre-Capture Verification Checklist

- [ ] Specimen ID (`fish_id`) and Session ID (`session_id`) confirmed against `specimen_registry.csv`.
- [ ] Camera lens cleaned with microfiber cloth.
- [ ] Operculum/Eye/Skin clean and free of extraneous debris or ice melt water pools.
- [ ] Touch-to-focus locked on anatomical target.
- [ ] Zero image beautification, portrait blur, or color filters applied by smartphone OS.
- [ ] Raw file saved directly with original camera filename.
- [ ] Image SHA-256 computed and recorded in `image_capture_manifest.csv`.

---

## 5. Post-Capture Quality & ROI Review

Every captured image must be reviewed by a researcher and logged in `image_quality_review.csv`:

```json
{
  "quality_review_status": "APPROVED",
  "roi_crop_required": false,
  "lighting_acceptable": true,
  "focus_acceptable": true,
  "glare_acceptable": true,
  "target_part_verified": true
}
```

If focus is blurry, glare obscures over 20% of target area, or lighting is severely underexposed, mark `quality_review_status = REJECTED` and re-capture.
