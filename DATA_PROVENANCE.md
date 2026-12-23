# FrameMind Knowledge Base & Data Provenance

FrameMind ships a **local, inspectable photographer knowledge base** rather than a black-box
model: `FrameMind/Resources/Knowledge/photographer_knowledge.json` (compiled by
`Tools/build_knowledge_base.py`). It drives:

- style ranking per scene (`intentStyleWeights`)
- EV bias tables and zoom ranges per style and lighting condition (`stylePriors`)
- the 13 **auto looks** applied to saved HEIF/JPEG photos with Core Image (`looks`)
- the 9 **pose plans** and their ghost-skeleton overlays + coaching cues (`poses`)
- the 16 **aesthetic ideas** ranked by scene, style, lighting and time of day (`aestheticIdeas`)

Every entry references one or more source IDs. The app shows the same source list and dataset
evidence under **Aesthetic Studio → Sources & method**.

> **What this is — and isn't.** FrameMind does not ship a neural network or redistribute any
> training images. The bundled JSON is a set of preapplied, source-backed priors: style weights,
> EV tables, zoom ranges, look recipes, poses and ideas compiled from real photographer education,
> trend reports and **aggregate statistics we computed from real open photo datasets**. At runtime
> it is combined with the user's own on-device feedback (SwiftData). Training a custom image model
> on full datasets remains future work; this knowledge base is the transparent, local foundation.

---

## 1. Real sources used

| ID | Source | Author / year | Kind | Used for |
|---|---|---|---|---|
| `unsplash_lite` | [Unsplash Lite Dataset 1.4.0](https://github.com/unsplash/datasets) · [terms](https://github.com/unsplash/datasets/blob/master/TERMS.md) | Unsplash + 25,000 contributing photographers, 2024 | Open dataset | EXIF, aspect-ratio and color-tone statistics for EV/zoom priors, look recipes and aesthetic ideas |
| `fivek` | [MIT-Adobe FiveK Dataset](https://data.csail.mit.edu/graphics/fivek/) | Bychkovsky, Paris, Chan, Durand (MIT CSAIL / Adobe), 2011 | Open research dataset | Tone/exposure philosophy: protect highlights, open shadows, keep natural contrast |
| `ava` | [AVA: A Large-Scale Database for Aesthetic Visual Analysis](https://ieeexplore.ieee.org/document/6247954) | Murray, Marchesotti, Perronnin, CVPR 2012 | Research dataset | Multi-dimensional aesthetic style vocabulary (rule of thirds, grain, silhouettes, soft focus, shallow DOF, …) |
| `hsm_pose` | [PHOT-220 Lesson 4 — Posing fundamentals: body, weight and hands](https://hsmuniversity.org/us/course/phot-220-portrait-photography/lesson-4-posing-fundamentals-body-weight-and-hands) | HSM University, 2026 | Photographer / photography education | Pose plans: 30–45° body angle, weight on the back foot, S-curve, space at the waist, hands with a job, camera height |
| `slr_pose` | [Simple Posing Guide for Natural and Authentic Portraits](https://www.slrlounge.com/simple-posing-guide-for-natural-authentic-portraits/) | Pye Jirsa, SLR Lounge, 2022 | Working photographer education | Candid movement cues, hand placement, staggering toward the light, interaction prompts |
| `adobe_golden` | [When is golden hour & how to do golden hour photography](https://www.adobe.com/creativecloud/photography/technique/golden-hour.html) | Adobe Creative Cloud — photographers Jenn Byrne, Tina Tryforos, Steve Schwindt, David Green | Photographer guide | Golden hour softness/warmth, backlight exposure, lifting shadows and pulling highlights, fill light |
| `nikon_golden` | [How to make the most of golden hour with backlighting](https://www.nikon.co.uk/en_GB/learn-and-explore/magazine/tips-and-tricks/make-the-most-of-golden-hour-with-backlighting) | Nikon — landscape photographer Scott Antcliffe | Photographer guide | Backlit exposure compensation, metering discipline, low ISO, silhouette vs balanced exposure |
| `stills_2026` | [Stills 2026 Trends Report — photography trends summary](https://creativeboom.com/insight/stills-trends-report-demonstrates-how-bold-human-centred-design-is-defining-2026/) | Stills / Tom May, Creative Boom, 2026 | Trend report | Direct flash, grunge/grain, distorted wide-angle, sensory storytelling, human-centred imperfection |
| `mavie_2026` | [Gen Z Photo Trends 2026: Viral Instagram Aesthetics, Poses & Digicam Vibes](https://maviecollective.in/blogs/journal/gen-z-photo-trends-2026) | Mavie Collective, 2026 | Trend report | Digicam/direct-flash looks, photo dumps, candid and movement poses, detail shots, imperfect frames |

All articles and datasets are **summarized and transformed** into independent rules, vectors and
recipes. No article text, dataset image or dataset file is redistributed inside the app.

---

## 2. What we computed from the Unsplash Lite dataset

Unsplash Lite is a public 25,000-photo dataset with EXIF, dimensions, captions and engagement
metadata from real contributing photographers. We queried it through the public Parquet mirror
[`1aurent/unsplash-lite`](https://huggingface.co/datasets/1aurent/unsplash-lite) with DuckDB
(columns only; no images downloaded for the EXIF pass).

### 2.1 EXIF, orientation and caption themes (25,000 photos)

| Metric | Value |
|---|---|
| Photos | 25,000 |
| Photos with focal length / aperture / ISO | 21,394 / 21,340 / 21,758 |
| Portrait orientation (`aspect < 0.9`) | 43.5% |
| Landscape (`aspect > 1.1`) / square | 54.8% / 1.7% |
| Median focal length (35 mm-equivalent EXIF) | 43 mm |
| Median aperture / ISO | f/4.0 / ISO 200 |
| Caption theme `portrait` (n=3,267) | 51% portrait orientation, median 35 mm, f/2.8, ISO 200 |
| Caption theme `golden hour` (n=929) | median 45 mm, f/5.0, ISO 160, 36% portrait |
| Caption theme `night` (n=1,011) | median 24 mm, ISO 800, 40% portrait |
| Caption theme `street` (n=293) | median 28 mm, f/3.5, ISO 200 |

These numbers inform the style zoom ranges and lighting notes (e.g., portrait photos skew toward
35 mm and fast apertures, street toward 28 mm, night toward much higher ISO).

### 2.2 Tone sample (456 photos)

For color/tone calibration we downloaded a small thumbnail (`w=128`, JPEG) of each of the
top-downloaded 64 photos per keyword slice (57 for `minimal`; 80 for the overall popular slice).
Each image was resized to 64×64 and summarized with:

- **luma** = Rec. 709 luminance / 255, averaged per image and then across the slice
- **contrast** = standard deviation of luma (slice median)
- **saturation** = HSV saturation (pixels with value > 0.08, slice median)
- **warmth** = (R − B) / 255 (slice median)

| Slice | n | Mean luma | Median contrast | Median saturation | Median warmth |
|---|---|---|---|---|---|
| `golden_hour` (golden hour / sunset / sunrise) | 64 | 0.455 | 0.200 | 0.364 | **+0.064** |
| `portrait` (portrait / woman / man / girl / boy / person / couple / model) | 64 | 0.437 | 0.181 | 0.296 | +0.010 |
| `night` (night / evening / midnight / star) | 64 | **0.297** | 0.143 | 0.380 | **−0.037** |
| `street` (street / alley / crosswalk / city) | 64 | 0.419 | 0.189 | 0.261 | +0.001 |
| `minimal` (minimalist / minimal / white background / negative space) | 57 | **0.739** | 0.170 | **0.079** | +0.016 |
| popular overall (top 80 by downloads) | 80 | 0.446 | 0.183 | 0.376 | −0.007 |

How these became app behavior:

- **Golden Hour look** gets a warm bias (`warmth 0.38`), lifted exposure and bloom, reflecting the
  warm, bright golden-hour slice plus Adobe/Nikon guidance to keep highlights creamy.
- **Soft Minimal look** gets higher exposure, lower contrast and reduced saturation, reflecting the
  bright, low-saturation minimal slice.
- **Moody Cinema / Afterglow** lean into lower exposure / deeper contrast and lifted shadows,
  reflecting the darker night slice while protecting faces (FiveK-inspired tone discipline).
- **Street Contrast** gets cool, contrasty treatment, and **Y2K Flash** gets cool, hard contrast
  with grain and vignette, echoing the digicam/direct-flash trend reports.

Aggregated values are stored in `datasetEvidence` inside the JSON. The thumbnails themselves are
not shipped and were only used transiently for aggregate statistics, consistent with the
Unsplash Dataset Terms (no redistribution of images).

### 2.3 MIT-Adobe FiveK and AVA

- **FiveK**: 5,000 RAW photographs, each retouched by five trained photo retouchers (25,000
  outputs). We use its published structure as the tone-philosophy reference for EV tables and look
  recipes: recover highlights, open shadows, avoid clipped skin, aim for natural contrast. We did
  not download or redistribute the RAW/TIFF corpus.
- **AVA**: 250,000+ rated images with 66 semantic tags and 14 style tags. It informs the
  multi-dimensional vocabulary of aesthetic ideas (rule of thirds, grain, silhouette, soft focus,
  shallow depth of field, complementary color, etc.) and the use of separate composition, light,
  color and texture concepts.

---

## 3. Curated rule tables

`Tools/build_knowledge_base.py` holds the human-readable source tables:

- **`INTENT_STYLE_WEIGHTS`**: 7 scene intents × 13 styles. Weights reflect the cited training data
  (for example `goldenHour` tops `BACKLIT_SUBJECT`, `softMinimal` rises in close-up/half portraits,
  `y2kFlash` rises in low-light/group scenes). Every style appears in every intent.
- **`STYLE_PRIORS`**: each style has a 6-condition EV bias table (`balanced`, `lowLight`, `backlit`,
  `harsh`, `overexposed`, `underexposed`), a display-zoom range, a default look and three preferred
  pose plans.
- **`LOOKS`**: 13 Core Image recipes (`exposureEV`, brightness, contrast, saturation, vibrance,
  warmth/tint biases, bloom, grain, vignette, fade) with swatches and source references.
- **`POSES`**: 9 pose plans with photographer-guided instructions, short coach cues, camera hints,
  common mistakes and normalized skeleton keypoints.
- **`IDEAS`**: 16 aesthetic ideas tagged by intent, style, lighting condition and daypart.

### Integrity checks (run in CI tests)

`KnowledgeBaseTests` verifies at test time that:

- the bundled JSON is present and decodes
- every style has a prior and a look, with all 6 lighting keys and a valid zoom range
- every source reference resolves
- all pose keypoints use known joints and normalized coordinates
- the fallback style order in `PhotoStyle.swift` matches the weights in the JSON
- Unsplash dataset evidence contains the real aggregate values (25,000 photos, 43 mm median,
  43.48% portrait, 456 tone samples, etc.)

---

## 4. How priors are used at runtime

1. **`StyleRecommender`** uses `intentStyleWeights` as base scores, then adds the local learned
   affinity from `LearnedProfile`.
2. **`AutoTuner`** receives the active style's `StylePrior`: its EV bias is selected from the
   lighting table, then blended 28% with the user's learned EV preference and clamped to hardware
   limits. Its zoom range replaces the generic fallback range, with subject-size correction,
   learned-zoom blending, front-camera cap and hardware clamping.
3. **`AestheticAdvisor`** ranks ideas by scene intent, selected style, lighting condition and
   daypart (local time; no location/weather).
4. **`PoseAdvisor`** ranks poses by scene intent, selected style and the style's curated pose IDs.
   The top suggestion becomes the ghost pose plan + coach cue; the user can pin another pose.
5. **`PhotoGrader`** applies the active look's Core Image recipe to saved HEIF/JPEG captures.
   ProRAW is never graded; the live preview stays neutral so Vision, metering and focus operate on
   the true scene.

---

## 5. Licenses and attribution

- **Unsplash Lite Dataset 1.4.0** — used under the [Unsplash Dataset Terms](https://github.com/unsplash/datasets/blob/master/TERMS.md).
  Lite data may be used for commercial and non-commercial purposes; images may not be redistributed.
  FrameMind bundles only derived aggregates and attributes Unsplash in-app and here.
- **MIT-Adobe FiveK** — [Adobe License](https://data.csail.mit.edu/graphics/fivek/legal/LicenseAdobe.txt)
  and [Adobe-MIT License](https://data.csail.mit.edu/graphics/fivek/legal/LicenseAdobeMIT.txt) cover the dataset files.
  FrameMind does not redistribute the files.
- **AVA** — research dataset from Murray et al.; not redistributed.
- **Articles / guides** — summarized and paraphrased with links for attribution; no long excerpts
  are reproduced. Photographers and authors retain all rights to their original work.
- **FrameMind code and compiled knowledge tables** — MIT License (see `LICENSE`).

If you use the bundled knowledge base in research, cite the original datasets/articles above and
FrameMind (`https://github.com/ajkompaw/FrameMind-iOS`).

---

## 6. Regenerating the JSON

```bash
python Tools/build_knowledge_base.py
```

The script validates cross-references, ranges and source IDs before writing
`FrameMind/Resources/Knowledge/photographer_knowledge.json`. The optional helper
`Tools/analyze_unsplash_lite.py` reproduces the Unsplash Lite queries and tone sampling if you have
`duckdb` and `Pillow` installed; it downloads thumbnails transiently and writes only aggregates.

---

## 7. Limitations & next steps

- These are **curated priors**, not weights learned by training a vision model on full-resolution
  photos. They are deliberately transparent and small enough to ship in an offline app.
- Caption-based slicing of Unsplash photos is approximate and was only used for aggregate trends.
- Look recipes are starting points; skin-tone preservation (especially deeper skin tones) should be
  validated on real devices and can be tuned per look with the same JSON schema.
- A future version can add an optional offline-trained Core ML aesthetic scorer trained on
  permissively licensed data, using the same `StylePrior`/look/pose schema as its output layer.
