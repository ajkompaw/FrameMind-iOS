# FrameMind Knowledge Base & Data Provenance

FrameMind ships two local AI layers:

1. A **curated, inspectable photographer knowledge base** —
   `FrameMind/Resources/Knowledge/photographer_knowledge.json` (compiled by
   `Tools/build_knowledge_base.py`). It drives:
   - style ranking per scene (`intentStyleWeights`)
   - EV bias tables and zoom ranges per style and lighting condition (`stylePriors`)
   - the 13 **auto looks** applied to saved HEIF/JPEG photos with Core Image (`looks`)
   - the **25 pose plans** (including 9 animated dynamic poses) and their ghost-skeleton
     overlays + coaching cues (`poses`)
   - the 16 **aesthetic ideas** ranked by scene, style, lighting and time of day (`aestheticIdeas`)
2. A **trained Core ML model** — `FrameMind/Resources/Models/PoseContextRanker.mlmodel`,
   trained from COCO 2017 annotations by the reproducible pipeline in `Training/`.
   `PoseContextModel` runs it on-device and `PoseRanker` blends its scene→pose
   compatibility score with the curated priors, scanned outfit/environment, composition
   geometry and sun/shade read.

Every entry references one or more source IDs. The app shows the same source list, dataset
evidence and model card under **Aesthetic Studio → Sources & method**.

> **What this is — and isn't.** The JSON knowledge base is a set of preapplied,
> source-backed priors compiled from real photographer education, trend reports and
> **aggregate statistics computed from real open photo datasets**. No dataset images are
> redistributed. The Core ML model is a small neural network trained on **COCO 2017
> annotations only** (no images downloaded): it learns which general body shapes occur in
> which scene contexts, with validation metrics reported in `Training/MODEL_CARD.md`. At
> runtime both layers are combined with the user's own on-device feedback (SwiftData) and
> live Vision/ARKit analysis. There is still no learned aesthetic-quality network trained
> on professional photographs.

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
| `coco_2017` | [COCO 2017 person_keypoints + captions annotations](https://cocodataset.org/#download) | COCO Consortium (Tsung-Yi Lin et al.), 2017 | Open dataset | Real pose/context supervision for the bundled Core ML `PoseContextRanker`; annotations only, images not downloaded |

All articles and datasets are **summarized and transformed** into independent rules, vectors and
recipes. No article text, dataset image or dataset file is redistributed inside the app. The
COCO 2017 **annotations** are used to train the bundled model weights; no COCO images or caption
text are shipped or needed at runtime.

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

### 2.4 Trained Core ML pose ranker (COCO 2017 annotations)

`Training/` trains the app's one neural model, `PoseContextRanker.mlmodel`, using **COCO
2017 annotations only** — `person_keypoints_{train,val}2017.json` and
`captions_{train,val}2017.json` from <https://cocodataset.org/#download>. No COCO images
were downloaded; captions were reduced to environment keyword buckets.

| Item | Value |
|---|---|
| Train person images with valid pose + caption | 51,234 (from 53,044 images with a person) |
| Train samples after horizontal-flip augmentation + sampling | 90,000 (capped from a 102,468 pool) |
| Validation person images (held out, fixed same-environment negatives) | 2,117 |
| Input | 63 floats: 24-d context (9 environment one-hot, 3 people buckets, 3 framing buckets, 3 open-side buckets, 3 orientation buckets, coverage, normalized people count, center offset) + 39-d pose (13 torso-normalized COCO joints × x, y, visible) |
| Model | MLP `63 → 96 → 48 → 1`; ReLU hidden layers, dropout 0.10, sigmoid output |
| Objective | Real (context, pose) pairs vs mismatched pairs (50% same-environment hard negatives, 50% random) |
| Training | AdamW, lr 1.5e-3, weight decay 1e-4, batch 512, 12 epochs, best epoch 9 by val ROC-AUC; 441.6 s CPU |
| Validation | **ROC-AUC 0.7897**, **accuracy 0.7156** (held-out val, same-environment negatives) |
| Export | `NeuralNetworkBuilder` legacy NeuralNetwork spec: `features[63] → innerProduct(96) → ReLU → innerProduct(48) → ReLU → innerProduct(1) → sigmoid → score[1]` |
| Golden parity | PyTorch 0.51082647 vs NumPy mirror 0.51082641 (exported Core ML model scored on Simulator via `TrainingPipelineTests`) |
| License | COCO annotations CC BY 4.0; model weights + pipeline MIT |

Full details, intended use, bias and limitations are in [`Training/MODEL_CARD.md`](Training/MODEL_CARD.md)
and the reproduction steps in [`Training/README.md`](Training/README.md). The first
unaugmented baseline run (51,234 train samples, 12 epochs) reached ROC-AUC 0.7829; the
shipped model uses horizontal-flip augmentation and reached 0.7897.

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
- **`POSES`**: 25 pose plans (9 animated dynamic poses with 2-3 keyframes; plus formal,
  street, seated, crouch, cosplay, mirror and angle studies) with photographer-guided
  instructions, short coach cues, camera hints, common mistakes, family/angle/outfit/
  environment tags and normalized skeleton keypoints. Metadata lives in
  `Tools/pose_library_extras.py`.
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
   daypart (local device clock; optional location is used only by `SunAdvisor`/`SolarMath` for sun geometry, never for weather).
4. **`PoseRanker`** ranks all 25 poses with curated style/intent priors, the trained Core ML
   compatibility score, detected outfit (`formal`, `casual`, `street`, `cosplay`, `athletic`,
   `outerwear`), scanned environment, composition (leading lines, symmetry, natural frame,
   open side) and sun/shade read. The top suggestion becomes the animated ghost pose plan
   + coach cue unless the user pins or clears a pose.
5. **`GazeAdvisor`, `SunAdvisor`, `CompositionAnalyzer`, `SurroundingsClassifier`** run purely
   on-device to produce the eye/look target, sun/shadow placement advice, composition
   overlay and environment/outfit buckets used above. `SolarMath` uses optional location +
   compass; without permission the sun advisor falls back to frame analysis.
6. **`ARPoseStudioView`** uses ARKit horizontal raycasts + RealityKit to place the 3D pose
   ghost at a real floor spot; it needs no data or network.
7. **`PhotoGrader`** applies the active look's Core Image recipe to saved HEIF/JPEG captures.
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
- **COCO 2017 annotations** — © COCO Consortium; annotations are licensed under
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). COCO images remain under their
  respective Flickr licenses and were **not downloaded or redistributed**. Captions were used
  only transiently to derive environment keyword buckets for training; no caption text ships.
- **Training pipeline code, `PoseContextRanker` weights and compiled knowledge tables** —
  MIT License (see `LICENSE`).

If you use the bundled knowledge base in research, cite the original datasets/articles above and
FrameMind (`https://github.com/ajkompaw/FrameMind-iOS`).

---

## 6. Regenerating the JSON

```bash
python Tools/build_knowledge_base.py
```

The script validates cross-references, ranges and source IDs before writing
`FrameMind/Resources/Knowledge/photographer_knowledge.json`. When
`Training/artifacts/metrics.json` is present it also embeds the trained model card and
COCO dataset evidence.

To retrain and re-export the model, follow [`Training/README.md`](Training/README.md):

```bash
python Training/train_pose_ranker.py --annotations ./annotations --out Training/artifacts
python Training/export_coreml.py        # needs coremltools; copies .mlmodel into app resources
python Tools/build_knowledge_base.py    # refresh the bundled model card/metrics
``` The optional helper
`Tools/analyze_unsplash_lite.py` reproduces the Unsplash Lite queries and tone sampling if you have
`duckdb` and `Pillow` installed; it downloads thumbnails transiently and writes only aggregates.

---

## 7. Limitations & next steps

- These are **curated priors**, not weights learned by training a vision model on full-resolution
  photos. They are deliberately transparent and small enough to ship in an offline app.
- Caption-based slicing of Unsplash photos is approximate and was only used for aggregate trends.
- **No learned image-quality model yet.** `PoseContextRanker` is trained from COCO
  annotations, not from professional portfolio judgments; it learns scene/pose co-occurrence
  and general body geometry, and can reflect dataset biases (for example, COCO's caption
  vocabulary skews toward everyday scenes rather than high-fashion or cosplay contexts). It
  is deliberately one signal among curated photographer rules, scanned geometry and the
  user's local feedback. See `Training/MODEL_CARD.md` for metrics and limitations.
- **Outfit detection is label-based.** `SurroundingsClassifier` maps Vision classification
  labels (for example "suit", "hoodie", "costume") into outfit families; it is not a dedicated
  clothing parser and can miss dark/monochrome or partially occluded outfits. Confidence and
  evidence labels are shown in Aesthetic Studio.
- **Sun/shadow geometry needs optional location.** Without location permission the app
  estimates light direction from the frame's brightest side and backlight; with location,
  solar altitude/azimuth is approximate (~1-2°) and heading accuracy depends on the compass.
  Indoors the sun advisor intentionally switches to window/lamplight guidance.
- **Eyes are a coarse gaze heuristic.** Landmark contour aspect ratio and pupil offset do not
  replace calibrated eye tracking; glasses, hair, head angle, and small faces reduce accuracy.
  The app shows the detected eye rings so users can see what was read.
- **AR placement depends on device and lighting.** `ARWorldTrackingConfiguration` needs an
  ARKit-capable iPhone and a textured floor; featureless carpets or very dark rooms may delay
  raycasts. The AR scene is a 2.5D mannequin projected onto a vertical plane at the floor
  anchor (not a full 3D body mesh), and it requires the rear camera.
- Caption-based slicing of Unsplash photos and COCO captions is approximate and was only used
  for aggregate trends / environment buckets.
- Look recipes are starting points; skin-tone preservation (especially deeper skin tones) should be
  validated on real devices and can be tuned per look with the same JSON schema.
- A future version can add an optional offline-trained Core ML aesthetic scorer trained on
  permissively licensed photography with explicit photographer ratings, using the same
  `StylePrior`/look/pose schema as its output layer.
