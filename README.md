# FrameMind

**An open-source, local-first AI photography coach for iPhone.** Point the camera at a scene or a friend: FrameMind reads the moment, suggests a photo style, tunes the camera as you compose, and gives you one calm, actionable tip at a time.

Built with **Swift 6**, **SwiftUI**, **Observation**, **async/await**, **AVFoundation**, **Apple Vision**, **CoreMotion**, **Core Image**, **CoreLocation**, **ARKit + RealityKit**, **Core ML**, **SwiftData**, and an inspectable **photographer knowledge base** compiled from real photographer education, 2026 trend reports and aggregate statistics of open photo datasets (Unsplash Lite, MIT-Adobe FiveK, AVA). It also ships **PoseContextRanker**, a small Core ML pose-compatibility network trained from COCO 2017 annotations by the reproducible pipeline in [`Training/`](Training/README.md). No third-party SDKs, no accounts, no analytics, no network code.

<p align="center">
  <img src="FrameMind/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="140" alt="FrameMind app icon" />
</p>

---

## What it does

- **Starts from real data, preapplied.** A bundled, cited knowledge base (`photographer_knowledge.json`) provides style weights per scene, EV tables per lighting condition, zoom ranges, 13 Core Image auto-look recipes, **25 pose plans** (including **9 animated dynamic poses** across walk, spin, jump, run, dance, cape sweep, hero landing, spell cast and hair flip) and 16 aesthetic ideas — grounded in working-photographer guides, trend reports and real open-dataset statistics. Every entry is traceable to its source inside the app.
- **Ships a real trained Core ML model.** `PoseContextRanker.mlmodel` is a 63→96→48→1 MLP trained by `Training/train_pose_ranker.py` on filtered COCO 2017 keypoint + caption annotations, exported with `NeuralNetworkBuilder`, bundled in the app and run on-device with Core ML. It scores every pose against the scanned environment, framing, people count and open side; `PoseRanker` blends that score with photographer priors, detected outfit, composition and sun/shade read. See [`Training/MODEL_CARD.md`](Training/MODEL_CARD.md).
- **Scans surroundings, outfit and composition live.** Apple Vision `ClassifyImageRequest` labels are mapped on-device to environment buckets (nature, urban, beach, café, indoor, night, stage, plain) and outfit families (**casual, formal, street, cosplay, athletic, outerwear**). A Hough/Sobel pass over the luma grid finds **leading lines, their vanishing point, symmetry, natural frames, open space, the brightest side and shadow coverage/side**.
- **Detects eyes and tells the subject where to look.** Vision face landmarks provide eye contours and pupils; FrameMind estimates openness (blink), gaze offset and live eye positions, then chooses the best **look target** — the lens, a side sun, the leading-line vanishing point, open space, a rim light, the reflected lens or the pose's action line — and draws it on the viewfinder with a coaching cue.
- **Sun & shadow guidance from location + surroundings.** With optional when-in-use location and compass, NOAA solar equations run on-device to compute the sun's altitude and azimuth right now. FrameMind compares that with the frame's bright side, shadows and indoor/outdoor read, then recommends where to stand and turn: 45° into side sun, backlit rim, open shade for high sun, window light indoors, or the brightest practical light after sunset.
- **AR pose placement.** An AR Studio (ARKit + RealityKit) lets you aim at the real floor, tap **Place**, and drop a 3D ghost mannequin of the selected pose at that exact standing spot. Dynamic poses animate their authored keyframes in 3D; a floor footprint marks the spot and you can move or reset it.
- **Reads the scene at ~7 FPS, on-device.** Apple Vision detects faces, facial landmarks/eyes, body pose, image-classification labels, and (on depth-capable hardware) optional 3D body pose. A fast luma/histogram pass spots low light, backlight, harsh shadows, clipping, leading lines and shadow balance.
- **Suggests a style you can tap.** A compact pill row such as *“Looks like a portrait → Try: Cinematic Half-Body | Soft Minimal | Candid”* ranks three styles for the moment — including aesthetic-forward looks like **Golden Hour**, **Soft Minimal**, **Film Diary**, **Moody Cinema** and **Y2K Flash**.
- **Auto-tunes the camera from the data.** With **AI Auto-Tune** on, FrameMind smoothly ramps zoom, applies the style's EV table for the detected lighting, and anchors focus / metering to the primary face or subject.
- **Aesthetic Studio.** A wand button opens a live AI scan card (environment, outfit, composition, sun, gaze, model status), filters for **All / Dynamic / Formal / Street / Casual / Cosplay / Seated / Angles**, 25 pose cards with animated thumbnails, looks, scene-aware ideas, AR placement and the real sources behind every rule.
- **Coaches one thing at a time.** A single pill gives lighting, sun/shade placement, angle, framing, eye/gaze, or pose advice. Stability and cooldown rules keep text from flickering; active pose plans supply photographer-written cues when the pose category wins.
- **Draws only useful guides.** Rule-of-thirds grid, live horizon level, tracked pose skeleton, dashed/animated pose-plan ghost with angle badge, subject reticle, composition scan (leading lines, vanishing point, symmetry axis, natural frame, open-side chevrons), eye markers + look-target reticle, sun marker + shadow arrow, and a tap-to-focus indicator — each toggleable.
- **Captures full-resolution photos.** HEIF, JPEG, or Apple ProRAW (DNG) on supported devices, saved into a dedicated **FrameMind** album in Photos. HEIF/JPEG captures get the active look baked in with Core Image; ProRAW stays ungraded.
- **Learns your taste locally.** A quick 👍 / 👎 after each shot feeds a SwiftData profile. Future style rankings, zoom blends, and exposure nudges adapt on top of the bundled priors. The **Learned Style** sheet shows what was learned and can reset it.
- **Pro controls when you want them.** Lock Zoom / Exposure / Focus individually, or take full manual control of ISO, shutter speed, lens focus, white balance temperature, exposure compensation, and zoom.

---

## Requirements

| | |
|---|---|
| Platform | iOS 18.0+ (iPhone) |
| Language | Swift 6 (`SWIFT_VERSION = 6.0`, strict concurrency) |
| IDE | Xcode 16 or newer (compatible with Xcode 27 / iOS 27 SDK) |
| Project generation | [XcodeGen](https://github.com/yonaskolb/XcodeGen) |
| Device | A physical iPhone is required for the camera, Vision requests, motion, and photo capture. The Simulator can compile and run unit tests, but has no camera. |

---

## Getting started

> **Installing on a physical iPhone?** See [INSTALL_MAC.md](INSTALL_MAC.md) for a step-by-step guide to moving the project to a Mac, Xcode signing, Developer Mode, and running on your iPhone.

```bash
# 1. Install XcodeGen (once)
brew install xcodegen

# 2. Generate the Xcode project from project.yml
cd FrameMind-iOS
xcodegen generate

# 3. Open and run
open FrameMind.xcodeproj
```

In Xcode, select the **FrameMind** scheme, pick your team under **Signing & Capabilities**, choose a connected iPhone, and press **Run**.

> The generated `FrameMind.xcodeproj` is intentionally git-ignored. `project.yml` is the source of truth.

### Permissions

FrameMind asks only for what it uses:

| Key | When it is requested | Why |
|---|---|---|
| `NSCameraUsageDescription` | On the onboarding gate | Live viewfinder + on-device analysis |
| `NSPhotoLibraryAddUsageDescription` | First saved photo | Add captures to the **FrameMind** album |
| `NSPhotoLibraryUsageDescription` | First saved photo | Find or create the **FrameMind** album |
| `NSMotionUsageDescription` | When the camera starts | Live horizon line + camera-angle coaching |
| `NSLocationWhenInUseUsageDescription` | When the camera starts (optional) | On-device sun altitude/azimuth from location + compass; never uploaded or stored |

Photo library access is not requested until the first shutter press. If you decline, the camera still works; FrameMind simply reports that it could not save. If you decline location, the sun/shade advisor falls back to estimating the key light and shadows from the live frame.

---

## Using FrameMind

1. **Enable Camera** on the onboarding screen.
2. Point the phone at a person or scene. Within a few frames:
   - the top status strip shows the scene classification, lighting health, and a tiny luma histogram;
   - the style pills appear with the best three suggestions for that moment;
   - reticle brackets and a subtle pose guide lock onto the primary subject;
   - the dashed pose ghost (animated for dynamic poses) shows the AI-ranked pose with its angle class;
   - overlays show leading lines + vanishing point, eye rings + best look target, and the sun marker + shadow direction;
   - a single coaching pill appears when there is something worth improving.
3. Tap a style pill to override the suggestion. Your pick is remembered as a weak preference until the scene changes.
4. **AI Auto-Tune** is on by default. Tap it to stop automatic adjustments. Use the readout capsule (`1.5× · +0.3 EV · 1/60s`) to open **Camera Control**:
   - lock **Zoom**, **Exposure**, or **Focus** individually;
   - drag EV / zoom or pinch the viewfinder to take over;
   - enable manual exposure (ISO + shutter), manual focus, or manual white balance;
   - toggle guides, overlays, and capture format.
5. **Tap the viewfinder** to focus and meter at that point. Pinching automatically locks zoom to manual so AI Auto-Tune never fights your hands.
6. Press the **shutter**. The photo is saved to the **FrameMind** album, and a short feedback pill appears: *“Saved to FrameMind · Like this look?”* Tap 👍 or 👎, or ignore it.
7. Open **Aesthetic Studio** (wand icon) to see the live AI scan (environment, detected outfit, composition, sun/shade and gaze), switch auto looks, browse all 25 poses by category, open **Place standing spot in AR**, and inspect the trained Core ML model card plus every dataset/photographer source.
8. Open the **Learned Style** button (brain icon) to see the local taste profile and to reset learned data.

If the shutter speed reported by the camera drops below **1/30 s**, a safety badge warns you that hand-held shots risk motion blur.

For a detailed source list, the real Unsplash/FiveK/AVA numbers and licensing notes, see [`DATA_PROVENANCE.md`](DATA_PROVENANCE.md).

---

## Architecture

FrameMind follows a light **MVVM + Clean Architecture** split: pure domain rules, a camera/data layer, and SwiftUI features. Everything critical is `Sendable` and testable.

```
FrameMind/
├── App/                     FrameMindApp, RootView
├── Core/                    CoordinateMapper (Vision ↔ preview geometry)
├── DesignSystem/            Theme, components, PoseSkeleton topology + thumbnails
├── Domain/
│   ├── Models/              SceneIntent, PhotoStyle, SceneSnapshot, SurroundingsInfo,
│   │                        PoseTaxonomy, LightingMetrics, MotionSnapshot,
│   │                        CameraHardwareState, CoachTip, LearnedProfile, ShutterSafety, …
│   ├── Knowledge/           PhotographerKnowledgeBase models + bundled JSON loader
│   └── Engines/             SceneClassifier, StyleRecommender, AutoTuner, CoachEngine,
│                            AestheticAdvisor, PoseAdvisor, PoseRanker, PoseContextModel,
│                            GazeAdvisor, SunAdvisor (solar math + sun/shadow guidance)
├── Data/
│   ├── Persistence/         PreferenceEvent (@Model), PreferenceRepository
│   ├── PhotoGrader          Core Image look pipeline for saved HEIF/JPEG captures
│   └── PhotoLibrarySaver    Saves into the “FrameMind” album
├── Analysis/
│   ├── LightingAnalyzer     Y-plane luma grid, histogram, backlight / low-light detection
│   ├── CompositionAnalyzer  Sobel + Hough leading lines, vanishing point, symmetry, frame, shadows
│   ├── SurroundingsClassifier  Vision ClassifyImageRequest labels → environment & outfit buckets
│   ├── PoseFeatureBuilder   63-float feature vector mirrored from Training/features.py
│   ├── SceneAnalyzer        Apple Vision requests + eyes + gaze → SceneSnapshot
│   └── SceneAnalysisPipeline  Actor: throttle + serialise analysis
├── Camera/
│   ├── CameraSessionManager AVCaptureSession, hardware control, photo capture
│   ├── RotationObserver     AVCaptureDevice.RotationCoordinator + KVO
│   ├── CameraPreviewView    UIViewRepresentable preview
│   ├── MotionLevelManager   CoreMotion gravity → roll / camera tilt
│   └── SolarLocationProvider  Optional on-device location + compass for solar geometry
└── Features/
    ├── Camera/              CameraViewModel, CameraScreen, PermissionGateView
    │   ├── HUD/             TopBar, StyleSelector, AutoTuneStrip, CoachTip,
    │   │                    Feedback, BottomControls
    │   └── ViewfinderOverlayView  Grid, horizon, reticle, live pose, animated ghost pose,
    │                              composition lines, eye/gaze target, sun/shadow, tap focus
    ├── AR/                  ARPoseStudioView + RealityKit 3D pose ghost placed on the floor
    └── Sheets/              AestheticStudioSheet, ProControlsSheet, LearnedStyleSheet
Resources/Knowledge/         photographer_knowledge.json (styles, EV tables, looks, 25 poses, ideas, sources, model card)
Resources/Models/            PoseContextRanker.mlmodel (trained Core ML pose ranker)
Training/                    features.py, train_pose_ranker.py, export_coreml.py, MODEL_CARD.md, artifacts/
Tools/                       build_knowledge_base.py, pose_library_extras.py, analyze_unsplash_lite.py
DATA_PROVENANCE.md           Real sources, dataset methods, licenses and limitations
```

### Data flow

```
AVCaptureVideoDataOutput ──(~7 FPS, newest-only AsyncStream)──▶ SceneAnalysisPipeline (actor)
                                                                       │
          SceneAnalyzer: Vision faces/landmarks(eyes)/poses + ClassifyImageRequest
                         LightingAnalyzer + CompositionAnalyzer (luma grid, Hough lines)
                                                                       │
                                                                 SceneSnapshot
                                                                       ▼
SwiftUI ◀── @Observable CameraViewModel (@MainActor) ◀── AutoTuner / StyleRecommender / CoachEngine
                 │            │                  ▲
                 │            │                  ├── CoreMotion (roll, tilt @ 20 Hz)
                 │            │                  ├── CoreLocation compass + SolarMath (optional, on-device)
                 │            │                  ├── PoseContextModel (bundled Core ML) + PoseRanker
                 │            │                  ├── GazeAdvisor / SunAdvisor
                 │            └── PreferenceRepository (SwiftData) ──▶ LearnedProfile
                 ▼
        CameraSessionManager ──▶ zoom / EV / focus point / manual controls
                 │
                 └── AVCapturePhotoOutput ──▶ PhotoLibrarySaver ──▶ Photos “FrameMind” album
```

### Threading contract

- **`sessionQueue`** (serial): every `AVCaptureSession` / `AVCaptureDevice` operation, including configuration, start/stop, zoom, EV, focus, white balance, and `capturePhoto`.
- **`videoOutputQueue`** (serial): `AVCaptureVideoDataOutputSampleBufferDelegate`. `alwaysDiscardsLateVideoFrames = true` plus a 1/7 s throttle. Frames enter an `AsyncStream` with `.bufferingNewest(1)` so a slow frame never builds a backlog.
- **`SceneAnalysisPipeline` actor**: serialises Vision work and re-checks a 1/7 s throttle with an in-flight guard. The viewfinder stays at display rate.
- **Main actor**: `CameraViewModel`, SwiftUI, `MotionLevelManager`, and `RotationObserver` (preview rotation + mirroring).
- **Locking discipline**: every `lockForConfiguration()` is paired with `defer { unlockForConfiguration() }`; all zoom, bias, ISO and duration values are clamped to hardware bounds before use.

---

## How the on-device AI works

### 1. Vision requests (`SceneAnalyzer`)

Running on physically rotated, unmirrored video buffers:

- `DetectFaceRectanglesRequest` → bounding boxes, yaw, pitch, roll, confidence.
- `DetectFaceLandmarksRequest` → seeded with the rectangle observations to confirm landmarks, refine face angles, and extract **eye contours and pupils** (`FaceObservation.Landmarks2D.leftEye/rightEye/leftPupil/rightPupil.points`). FrameMind derives eye centers, a coarse openness score (blink detection) and gaze offset; body-pose eye joints act as a fallback.
- `DetectHumanBodyPoseRequest` → body joints (`HumanBodyPoseObservation.allJoints(in:)`) for up to 8 people. Bounding boxes are derived from confident joints.
- `ClassifyImageRequest` → on-device scene labels mapped by `SurroundingsClassifier` into environment buckets and outfit families (casual, formal, street, cosplay, athletic, outerwear).
- `DetectHumanBodyPose3DRequest` → optional, gated by depth capability (`supportedDepthDataFormats`, LiDAR, TrueDepth) and run every 4th analyzed frame.

`SceneAnalyzer` maps Vision values into domain models (`FaceInfo` with `FaceEyes`, `SubjectPose`, `SurroundingsInfo`, `CompositionInfo`, `SceneSnapshot`). Vision space is **bottom-left, normalized, unmirrored**; that convention is preserved in the domain layer and converted only at the UI edge.

### 2. Scene classification (`SceneClassifier`)

Pure rules over face/body ratios and lighting flags:

| Condition | Intent |
|---|---|
| Person present + strong backlight | `BACKLIT_SUBJECT` |
| Low mean luma / low-light threshold | `LOW_LIGHT_SCENE` |
| No people | `GENERAL` |
| Two or more people | `GROUP_SHOT` |
| Ankles visible, knees with tall box, head-to-body ratio < 0.115, or body box ≥ 0.72 | `PORTRAIT_FULL` |
| Face fills ≥ 20% of frame height, head-to-body ratio ≥ 0.30, or small body box | `PORTRAIT_CLOSEUP` |
| Everything else with one person | `PORTRAIT_HALF` |

A 0...1 composition score (centering, size relative to the intent's target, headroom) is stored with each capture.

### 3. Lighting & histogram (`LightingAnalyzer`)

- Samples a strided 48×64 grid directly from the `420f` Y plane (or packed BGRA fallback) — no image conversion.
- Builds a 24-bin peak-normalized histogram, mean luma, highlight clip (≥ 0.94), shadow crush (≤ 0.06).
- Computes **subject luma** (face boxes expanded slightly; upper-body fallback) vs. **background luma**.
- Flags **backlit** when the subject is ≥ 0.16 darker than a bright background; **low light** from mean luma and highlight presence; overexposure, harsh light, and underexposure from clip/skew thresholds.

### 4. Style ranking (`StyleRecommender` + bundled priors + `LearnedProfile`)

Base scores come from the bundled knowledge base's `intentStyleWeights` (7 scene intents × 13 styles), compiled from the cited photographer guides, trend reports and dataset evidence. Each style also has a default look and preferred pose plans in the same JSON. If the bundle is unavailable, the fallback order in `SceneIntent.baseStyleIDs` is used.

The learned profile for that scene then adds `affinity × 0.5` and `+0.12` for the stored favorite style. Affinities are normalized to −1...1 and built from:

| Event | Weight toward a style |
|---|---|
| Capture, 👍 | +1.5 |
| Capture, pending | +0.2 |
| Capture, 👎 | −1.0 |
| Style pill pick | +0.6 |

For EV and zoom preferences, only non-disliked captures count (liked × 1.5, pending × 0.5). A style with a strong affinity gets a `sparkles` marker in its pill. The scene's top pick auto-selects only when the intent first changes; a manual choice is respected until the scene itself changes.

### 5. Automatic camera tuning (`AutoTuner`)

The `AutoTuner` is a pure, stateful value type. It works in **display zoom** (1.0 = wide lens) and converts using `AVCaptureDevice.displayVideoZoomFactorMultiplier` inside the camera manager, so virtual multi-camera devices (triple / dual-wide) map cleanly onto familiar 1× / 1.5× / 2× numbers.

- **Zoom candidate:** the style's curated zoom range from `StylePrior` (or the fallback in `PhotoStyle`) + subject-size correction + 22% blend of the learned preferred zoom. Front camera zoom is capped at 1.55×. Clamped to the style range and hardware display-zoom bounds.
- **Exposure bias candidate:** the style's EV table entry for the detected lighting condition (`balanced`, `lowLight`, `backlit`, `harsh`, `overexposed`, `underexposed`) from the bundled knowledge base. Example values: Soft Minimal +0.35 EV in balanced light, Golden Hour +0.55 EV when backlit, Y2K Flash +0.35 EV in low light, Moody Cinema −0.15 EV in balanced light. If no prior is supplied, generic rules apply (+0.8 EV for a dark backlit subject, +0.55...+0.9 EV in low light, −0.4 EV when overexposed, and so on). Blended 28% with the learned preferred EV and clamped to −1.5...+1.5 EV and hardware limits.
- **Focus / metering point:** primary face center (or the upper 15% of the body box), converted to top-left preview-normalized space with front-camera mirroring. The camera manager maps it through the preview layer's aspect-fill geometry and `captureDevicePointConverted(fromLayerPoint:)`, so it is correct at any orientation, zoom crop, or mirroring state.
- **Hysteresis:** on a style/intent/camera change, the new targets commit immediately. Otherwise zoom needs ≥ 0.08× change held for 1.2 s, EV needs ≥ 0.2 EV held for 0.8 s, and focus re-targets only after ≥ 0.07 normalized movement and at most once per 0.9 s. Targets are quantized to 0.05× and 0.1 EV.
- **Shutter safety:** `ShutterSafety` flags durations slower than 1/30 s; the HUD shows a warning badge and the coach prioritises a steady-hold tip.

Locks (`Zoom`, `Exposure`, `Focus`) and manual modes bypass the corresponding Auto-Tuner outputs. The HUD's slow-shutter warning reflects the actual hardware state regardless of AI mode.

### 6. Coaching (`CoachEngine` + `MotionLevelManager`)

`MotionLevelManager` reads `CMDeviceMotion.gravity` at 20 Hz and derives roll and camera tilt. The horizon line and angle tips use these values. `CoachEngine` picks the highest-priority candidate:

0. **Lighting safety** — backlit subject, slow shutter.
1. **Lighting & sun/shade** — sun overhead → move into open shade; side sun → turn 45° into it; below horizon → step to the brightest window/lamp; indoor → turn toward the bright window; then generic low light, harsh shadows, clipped highlights and underexposure.
2. **Angle** — horizon off by ≥ 3.2°, shooting down from above (> 22°), or shooting from below (< −20°).
3. **Framing** — step back for a full-body shot when feet are missing; group edge room; tight/loose headroom; subject too small; rule-of-thirds nudge.
4. **Eyes & gaze** — a blink produces “Eyes closed — open and hold your look on …”; when both eyes are visible and the measured gaze is off the best look target, the target's instruction is shown (lens, leading-line vanishing point, side sun, rim light, open space, action line or reflected lens).
5. **Pose** — if a pose plan is active (auto-suggested or picked in Aesthetic Studio), its photographer-written cue such as *“Weight on the back foot, one hand on the hip - make a triangle.”*; otherwise square shoulders with a frontal face, level hips, or a weight-shift suggestion from tracked landmarks.

**Anti-flicker state machine:** a new tip must persist for 0.45 s; a replacement must persist for 1.0 s; a clearing `nil` must persist for 1.3 s. Any visible tip is held at least 1.8 s, and changes are separated by a 1.6 s cooldown. At most one tip is ever returned.

### 7. Coordinate mapping (`CoordinateMapper`)

```
Vision normalized (bottom-left, unmirrored)
   │  x' = mirrored ? 1 - x : x      y' = 1 - y
   ▼
Preview image normalized (top-left, mirrored)
   │  aspect-fill scale = max(viewW / imageW, viewH / imageH)
   │  centered crop offsets
   ▼
View / preview-layer points
```

`AVCaptureDevice.RotationCoordinator` supplies separate preview and capture angles. The preview layer and the video data output follow the **preview angle**, so Vision's physically rotated buffers share the orientation of what the user sees. The photo output follows the **capture angle**, so saved photos are upright. Both cover Portrait, Landscape Left, and Landscape Right. Overlay geometry uses the oriented buffer size reported in `SceneSnapshot.imageSize`, then applies Y-flip and front-camera X-mirroring, so guides stay aligned after rotation or a camera flip.

### 8. Aesthetic Studio, auto looks & pose plans

- **Auto looks (`PhotoGrader`):** 13 Core Image recipes ship in the knowledge base. The active style selects its default look; the user can pin another in Aesthetic Studio. On capture, the look is baked into saved HEIF/JPEG data (exposure, color controls, vibrance, matte fade, warm/tint channel bias, bloom, vignette, soft-light grain, clamp). ProRAW is never graded, and the live preview stays neutral so Vision, metering and focus see the true scene. The feedback pill names the applied look.
- **Pose plans (`PoseRanker` + `PoseSkeleton`):** the top-ranked pose for the current scene/style is suggested automatically. The expanded library has **25 poses** with family, camera-angle class (`eyeLevel`, `lowAngle`, `highAngle`, `overhead`, `dutchTilt`, `wideAngle`), outfit tags and environment tags. **9 dynamic poses** carry 2–3 authored keyframes (`walking`, `hairFlip`, `spinTwirl`, `jumpMidAir`, `runMotion`, `danceFlow`, `capeSweep`, `heroLanding`, `dramaticCast`) that the ghost overlay and AR mannequin animate. The ghost aligns to the detected body (or a centered guide frame) with a name/angle/LOOP tag; tapping a pose card pins it, tapping again clears it. Pose guidance is adapted from HSM University and SLR Lounge photographer education; cosplay, formal, street and seated angles extend the library.
- **Aesthetic ideas (`AestheticAdvisor`):** 16 ideas (golden-hour rim light, window-light portrait, direct flash night, movie-still contrast, photo-dump frame, negative-space pop, low-angle streetwear, one blurry frame, sensory detail, …) are ranked by scene intent, selected style, lighting condition and local daypart. Each references real sources shown in the sheet.
- **Transparent provenance:** **Aesthetic Studio → Sources & method** shows the full source list, the dataset summaries, the trained Core ML model card and the compiled version. See [`DATA_PROVENANCE.md`](DATA_PROVENANCE.md) for methods, real Unsplash/FiveK/AVA/COCO numbers and licenses.

### 9. Trained Core ML pose ranker (`Training/` + `PoseContextModel` + `PoseRanker`)

- **Data:** COCO 2017 `person_keypoints_{train,val}2017.json` and `captions_{train,val}2017.json` — annotations only, no images downloaded. Captions are reduced to environment buckets.
- **Feature vector (63 floats):** 24-d context (9 environment one-hot, 3 people buckets, 3 framing buckets, 3 open-side buckets, 3 orientation buckets, coverage, normalized people count, center offset) + 39-d pose (13 torso-normalized COCO joints × x, y, visible). `Training/features.py` and `FrameMind/Analysis/PoseFeatureBuilder.swift` implement the same math and are locked together by golden-vector tests.
- **Task & model:** binary compatibility of (context, pose) with real poses as positives and random / same-environment mismatched poses as negatives. MLP `63 → 96 → 48 → 1`, ReLU hidden, dropout 0.10, sigmoid output; horizontal-flip augmentation on train.
- **Export:** `Training/export_coreml.py` writes a legacy NeuralNetwork Core ML spec with `NeuralNetworkBuilder` (innerProduct + ReLU + sigmoid), checks the layer list and reproduces the PyTorch golden score with NumPy. Xcode compiles the bundled `.mlmodel` to `.mlmodelc`.
- **On-device use:** `PoseContextModel.score(pose:context:)` returns the sigmoid score for each bundled pose. `PoseRanker` blends it with curated style/intent priors, detected outfit (`formal`, `casual`, `street`, `cosplay`, `athletic`, `outerwear`), scanned environment, composition geometry and sun/read. If the model cannot load, the ranker falls back to curated priors. Scores are cached for 2 s / until context bucket changes.
- **Honest limits:** see [`Training/MODEL_CARD.md`](Training/MODEL_CARD.md). COCO is a general-purpose dataset, so this model learns "which body shapes appear in which kinds of scenes", not professional aesthetic quality; it is one signal alongside curated photographer rules. No COCO images or captions are redistributed.

### 10. Surroundings, composition, gaze & sun/shadow (`CompositionAnalyzer`, `GazeAdvisor`, `SunAdvisor`)

- **Surroundings & outfit:** `ClassifyImageRequest` yields top labels; keyword buckets (confidence-weighted, with priority ordering) produce an environment and up to three outfit guesses with their evidence labels. This is heuristic label parsing, not a dedicated clothing classifier; accuracy depends on Vision's labels and is surfaced with confidence/evidence in Studio.
- **Composition scan:** Sobel edges over the 48×64 luma grid feed a 36-angle Hough accumulator; peaks are segment-trimmed and non-max-suppressed into up to four leading lines. Their weighted least-squares intersection gives a vanishing point when lines converge near the frame. The same grid yields mirror symmetry (axis at 0.5 when ≥ 0.72), open-space side, brightest point/side, shadow coverage (cells well below mean luma) and detected shadow side (darker lower quadrant). Natural frames come from doorway/window/arch labels or border-edge density.
- **Composition overlay:** leading lines glow in sky blue, the vanishing point gets a dashed ring + crosshair + tag, symmetry gets a dotted axis, natural frames get amber corner brackets, and open space gets animated-looking chevrons on the open edge.
- **Eyes & gaze:** eye landmarks give centers, pupils, openness (from eye-contour aspect ratio in pixels) and gaze offset. `GazeAdvisor` picks the look target by priority: close-up/group → lens; leading lines → vanishing point (unless spinning/mirror); dynamic pose → action line; side sun → light; overhead sun → open sky above in shade; backlit → rim light; indoor/below horizon → bright side; mirror → reflected lens; open side → looking room; otherwise lens. `isOnTarget` compares centered pupils (lens) or the gaze vector with the direction from the eyes to the target; blinking overrides. Overlay draws eye rings, pupil dots, a dashed gaze line and target reticle; the coach supplies the look instruction.
- **Sun & shadows:** `SolarLocationProvider` optionally reads `CLLocation` + `CLHeading` (true heading, magnetic fallback) on-device. `SolarMath` computes solar altitude/azimuth (NOAA-style approximation, ~1–2°). `SunAdvisor` compares solar placement relative to camera heading with the frame's bright side, shadow read, environment and lighting condition; it outputs placement (`front`, `sideLeft`, `sideRight`, `back`, `overhead`, `belowHorizon`, `indoor`), a key-light point, expected shadow side, and concrete placement + pose-shape instructions. Mismatches (e.g. compass says side-right but frame is brighter left) add a note to trust the frame/open shade. Without location it estimates from brightest side, backlight and harshness. Outdoors/urban/sun harshness → high sun tip tells you to move into open shade; side sun → 45° turn; indoor → window key. The overlay draws a sun marker, rays and a dashed shadow arrow.

### 11. AR pose placement (`ARPoseStudioView` + `PoseARViewRepresentable`)

- Opens from Aesthetic Studio's live scan card or active pose card as a full-screen AR experience.
- Uses `ARWorldTrackingConfiguration` with horizontal plane detection. Aim the center reticle at the real floor and tap **Place here** (or move the spot). `ARView.raycast(allowing: .estimatedPlane, alignment: .horizontal)` gives the world transform; an `AnchorEntity` is placed at that exact 3D position.
- A 3D mannequin is built from `PoseSkeleton.bones`: joint spheres and bone cylinders (`MeshResource.generateSphere` / `generateCylinder`) mapped from normalized keypoints to a ~1.72 m person, plus a floor disc marking the standing footprint. Dynamic poses animate their keyframes at ~15 Hz; pose changes rebuild the mannequin at the same anchor. Reset removes the anchor.
- AR is shown only when `ARWorldTrackingConfiguration.isSupported`; otherwise a clear fallback explains that the 2D viewfinder overlays (ghost pose, composition, gaze, sun) still work. AR needs the rear camera; the simulator has no camera.

### 12. Capture & learning loop

- **Capture:** `AVCapturePhotoOutput` with HEIF (HEVC) or JPEG; ProRAW (DNG) when `isAppleProRAWSupported`. `isAppleProRAWEnabled` is turned on before the session starts. Manual exposure requests `.speed` prioritization so the system honors custom shutter and ISO.
- **Saving:** `PhotoGrader` optionally bakes the active look into the captured data; `PhotoLibrarySaver` then requests read/write Photos access on the first save, finds or creates the **FrameMind** album, adds the asset, and links it to the album in one `performChanges` call.
- **Logging:** after a successful save, a `PreferenceEvent` records scene, style, source, zoom, exposure bias, ISO, shutter, composition score, lighting condition, and subject contrast. The event starts pending.
- **Feedback:** 👍 / 👎 sets the event to +1 / −1, recomputes the profile immediately, and re-ranks the style pills. Pending feedback auto-dismisses after 6.5 s and remains a weak signal.
- **Reset:** **Learned Style → Reset Learned Data** permanently deletes all local events after confirmation.

---

## Project configuration

### `project.yml`

- App target: `FrameMind` (iOS 18.0, iPhone, Swift 6, strict concurrency).
- Unit test target: `FrameMindTests` hosted in the app.
- Scheme: `FrameMind` builds the app, runs the tests with coverage, and archives Release.
- Bundle ID: `com.framemind.app` (change it to your own before device installs).
- `Resources/Info.plist` is explicit and excluded from resources; asset catalogs are compiled normally.
- `SWIFT_STRICT_CONCURRENCY: complete`, `SWIFT_VERSION: 6.0`.

### Continuous integration

`.github/workflows/ios-build.yml` runs on `macos-latest` (GitHub's current macOS runner image) with the latest stable Xcode:

1. Installs XcodeGen and generates `FrameMind.xcodeproj`.
2. Builds for the **generic iOS device SDK** with `CODE_SIGNING_ALLOWED=NO`.
3. Picks the first available iPhone simulator and runs all unit tests with coverage.
4. Uploads the `.xcresult` bundle as a workflow artifact.

---

## Tests

`FrameMindTests` contains 115 test methods across 19 suites covering the logic that does not require camera hardware:

| Suite | What it verifies |
|---|---|
| `CoordinateMapperTests` | Y-flip, front-camera mirroring, aspect-fill cropping/centering, focus-point geometry, IoU |
| `SceneClassifierTests` | All seven intents, lighting precedence, composition score bounds |
| `LightingAnalyzerTests` | Low light, synthetic backlit grid, balanced, clipping, invalid grid, real `420f` pixel-buffer sampling |
| `AutoTunerTests` | First-commit values, zoom hysteresis + stability, learned EV blending, hardware clamp, front zoom cap, shutter risk, focus movement batching, mirrored focus, knowledge-base EV/zoom prior override |
| `CoachEngineTests` | Priority order, every tip family, pose-plan cue, first-tip stability, spike rejection, hold/cooldown switching, clearing hysteresis |
| `StyleRecommenderTests` | Curated knowledge-base rankings, learned promotion, cross-scene isolation, limits |
| `KnowledgeBaseTests` | Bundled JSON loads from app resources; every style has a prior/look/lighting table; look recipes stay in safe ranges; every source/look/pose/idea reference resolves; fallback order matches JSON; real Unsplash evidence values; 25 poses with family/angle/outfit metadata; dynamic keyframes and trained model card are valid |
| `AestheticAdvisorTests` | Scene/style/light/daypart ranking, flash-night ideas, daypart buckets, sorting and limits |
| `PoseAdvisorTests` | Curated pose ranking for soft-minimal portraits, street full-body, low-light scenes; every scene has pose ideas |
| `TrainingPipelineTests` | Swift feature vector matches Python golden vector; bundled Core ML model loads and matches PyTorch golden score; context buckets match training spec; pose library covers dynamic/outfit/angle filters |
| `SurroundingsClassifierTests` | Vision labels → environment and outfit buckets (cosplay/stage, formal/urban, beach, empty) |
| `CompositionAnalyzerTests` | Synthetic diagonal luma grid → Hough leading lines + score; flat grid symmetry; bright-left shadow coverage/side + natural frame label |
| `GazeAdvisorTests` | Centered eyes on lens, looking away, blink detection, leading-line target, side-sun light target, dynamic action-line target, no-eyes fallback |
| `SunAdvisorTests` | NOAA solar altitude/azimuth sanity (equator equinox, London summer noon); compass heading → front/back/left/right placement + shadow side; high sun open-shade advice; indoor override; night below horizon; image fallback |
| `PoseRankerTests` | Formal outfit ranks formal poses; cosplay on stage ranks `cosplayIdle` + dynamic poses; Core ML model score can promote a pose; dynamic keyframe interpolation matches authored frames |
| `AIGuidanceCoachTests` | Off-target gaze / blink tips, high-sun tip, side-sun tip, indoor window-light tip via `CoachEngine` |
| `PhotoGraderTests` | Core Image look pipeline produces decodable images at the original dimensions; ProRAW and invalid data are never graded |
| `ShutterSafetyTests` | 1/30 s risk threshold, shutter formatting, warning text |
| `PreferenceRepositoryTests` | SwiftData in-memory storage, weighted profile maths, style picks, pending captures, reset, unknown IDs |

Run locally:

```bash
xcodegen generate
xcodebuild -project FrameMind.xcodeproj -scheme FrameMind \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro' \
  CODE_SIGNING_ALLOWED=NO test
```

---

## Verification notes

This repository was generated in a Windows environment without Xcode or an iOS SDK. Locally we verified: all Swift sources parse with zero tree-sitter syntax errors; the bundled knowledge JSON, `Info.plist`, YAML and asset catalogs validate; the Python training run produced the reported metrics; and `export_coreml.py` rebuilds the `.mlmodel`, confirms the layer list/input/output shapes, and matches the PyTorch golden score with NumPy. **Runtime Core ML execution, Swift 6 type-checking, the ARKit/RealityKit/Location APIs and the unit tests require macOS/iOS** — the GitHub Actions workflow (or any Mac with Xcode 16+) performs the authoritative compile, device-SDK build, simulator test run and Core ML golden-parity test. If a future SDK changes an AVFoundation, Vision, ARKit or Core ML signature, the CI log will point to the exact call site.

---

## Device notes & limitations

- **Physical iPhone required.** The Simulator has no camera, so onboarding shows a friendly “No camera is available” message and a retry button. Unit tests still run on the Simulator.
- **ProRAW** depends on the device and active camera. When unsupported, the ProRAW segment is hidden and the toggle is ignored. ProRAW captures are RAW-only DNGs (processed + RAW pairs are a straightforward extension of `makePhotoSettings`).
- **3D pose** is optional and only attempted when the active format supports depth or the device exposes LiDAR/TrueDepth hardware. It is scheduled every 4th analyzed frame and currently enriches the snapshot rather than driving Auto-Tune.
- **HEIF fallback:** if HEVC photo capture is unavailable, the manager falls back to JPEG while the format label may still read HEIF. Modern iPhones support HEVC.
- **Zoom UI** is capped at 8× for manual pinch/slider control even if the hardware allows more.
- **Auto exposure** cannot set a shutter speed directly without switching to custom exposure; the app warns about slow shutters rather than overriding the exposure system in AI mode. Use manual exposure to enforce a minimum shutter speed.
- **FrameMind is a still-photography camera.** Video recording, depth capture output, and cloud sync are intentionally out of scope.
- **Looks are applied to saved photos, not the live preview.** The preview stays neutral so Vision, metering and focus see the true scene; HEIF/JPEG captures are graded with Core Image. ProRAW is never graded. Look rendering happens after the shutter, so capture takes slightly longer when grading is enabled.
- **A curated knowledge base plus one small trained ranker.** The JSON layer is a curated, cited set of photographer rules and real dataset aggregates; the shipped neural model (`PoseContextRanker`) is trained from COCO 2017 annotations (no images) and only predicts pose–context compatibility. There is no learned aesthetic-quality model trained on professional photographs; see [`DATA_PROVENANCE.md`](DATA_PROVENANCE.md) and [`Training/MODEL_CARD.md`](Training/MODEL_CARD.md).
- **Optional location only for solar math.** If granted, latitude/longitude/heading are used on-device with NOAA equations to estimate sun altitude/azimuth. No network, weather service, or storage of location. Without permission, light direction and shadows are inferred from the live frame.
- **Outfit, eye and composition reads are heuristics on top of Vision/luma.** They are intentionally inspectable and shown with confidence/evidence. Dedicated garment segmentation, calibrated gaze tracking and LiDAR shadow mapping are natural next steps, not current claims.
- **AR placement is a 2.5D mannequin.** ARKit places the floor anchor; the skeleton is projected on a vertical plane, not a full 3D body mesh. AR requires an ARKit-capable iPhone and rear camera; unsupported devices show a fallback message.
- Front-camera photo output remains unmirrored (system default); the preview and all AI overlays are mirrored to match what you see.

---

## Contributing

Issues and pull requests are welcome. If you add a Vision request, camera control, or coaching rule:

1. Keep the pure logic in `Domain/Engines` and add tests in `FrameMindTests`.
2. Knowledge-base edits go in `Tools/build_knowledge_base.py` (or `photographer_knowledge.json`), must cite real source IDs, and must keep `KnowledgeBaseTests` green. See [`DATA_PROVENANCE.md`](DATA_PROVENANCE.md).
3. Never call `AVCaptureSession` / `AVCaptureDevice` APIs outside `CameraSessionManager`'s session queue.
4. Clamp every hardware value to its documented range and unlock configuration with `defer`.
5. Keep AI output to **one tip** and avoid adding new sources of rapid UI churn.
6. Do not add network calls, third-party analytics, or remote model downloads — local-first is a core constraint.

---

## License

MIT © 2026 FrameMind contributors. See [LICENSE](LICENSE).

The app icon is generated by `Scripts/make_app_icon.ps1` (or replaced with your own artwork).
