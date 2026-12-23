# FrameMind

**An open-source, local-first AI photography coach for iPhone.** Point the camera at a scene or a friend: FrameMind reads the moment, suggests a photo style, tunes the camera as you compose, and gives you one calm, actionable tip at a time.

Built with **Swift 6**, **SwiftUI**, **Observation**, **async/await**, **AVFoundation**, **Apple Vision**, **CoreMotion**, **Accelerate-friendly luma sampling**, and **SwiftData**. No third-party SDKs, no accounts, no analytics, no network code.

<p align="center">
  <img src="FrameMind/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="140" alt="FrameMind app icon" />
</p>

---

## What it does

- **Reads the scene at ~7 FPS, on-device.** Apple Vision detects faces, facial landmarks, body pose, and (on depth-capable hardware) optional 3D body pose. A fast luma/histogram pass spots low light, backlight, harsh shadows, and clipping.
- **Suggests a style you can tap.** A compact pill row such as *“Looks like a portrait → Try: Cinematic Half-Body | Candid | Rule of Thirds”* ranks three styles for the moment.
- **Auto-tunes the camera.** With **AI Auto-Tune** on, FrameMind smoothly ramps zoom, nudges exposure bias, and anchors focus / metering to the primary face or subject.
- **Coaches one thing at a time.** A single pill gives framing, angle, lighting, or pose advice. Stability and cooldown rules keep text from flickering.
- **Draws only useful guides.** Rule-of-thirds grid, live horizon level, pose skeleton + ghost silhouette, subject reticle, and a tap-to-focus indicator — each toggleable.
- **Captures full-resolution photos.** HEIF, JPEG, or Apple ProRAW (DNG) on supported devices, saved into a dedicated **FrameMind** album in Photos.
- **Learns your taste locally.** A quick 👍 / 👎 after each shot feeds a SwiftData profile. Future style rankings, zoom blends, and exposure nudges adapt to what you like. The **Learned Style** sheet shows what was learned and can reset it.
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

Photo library access is not requested until the first shutter press. If you decline, the camera still works; FrameMind simply reports that it could not save.

---

## Using FrameMind

1. **Enable Camera** on the onboarding screen.
2. Point the phone at a person or scene. Within a few frames:
   - the top status strip shows the scene classification, lighting health, and a tiny luma histogram;
   - the style pills appear with the best three suggestions for that moment;
   - reticle brackets and a subtle pose guide lock onto the primary subject;
   - a single coaching pill appears when there is something worth improving.
3. Tap a style pill to override the suggestion. Your pick is remembered as a weak preference until the scene changes.
4. **AI Auto-Tune** is on by default. Tap it to stop automatic adjustments. Use the readout capsule (`1.5× · +0.3 EV · 1/60s`) to open **Camera Control**:
   - lock **Zoom**, **Exposure**, or **Focus** individually;
   - drag EV / zoom or pinch the viewfinder to take over;
   - enable manual exposure (ISO + shutter), manual focus, or manual white balance;
   - toggle guides, overlays, and capture format.
5. **Tap the viewfinder** to focus and meter at that point. Pinching automatically locks zoom to manual so AI Auto-Tune never fights your hands.
6. Press the **shutter**. The photo is saved to the **FrameMind** album, and a short feedback pill appears: *“Saved to FrameMind · Like this look?”* Tap 👍 or 👎, or ignore it.
7. Open the **Learned Style** button (brain icon) to see the local taste profile and to reset learned data.

If the shutter speed reported by the camera drops below **1/30 s**, a safety badge warns you that hand-held shots risk motion blur.

---

## Architecture

FrameMind follows a light **MVVM + Clean Architecture** split: pure domain rules, a camera/data layer, and SwiftUI features. Everything critical is `Sendable` and testable.

```
FrameMind/
├── App/                     FrameMindApp, RootView
├── Core/                    CoordinateMapper (Vision ↔ preview geometry)
├── DesignSystem/            Theme, colours, haptics, reusable components
├── Domain/
│   ├── Models/              SceneIntent, PhotoStyle, SceneSnapshot, LightingMetrics,
│   │                        MotionSnapshot, CameraHardwareState, CoachTip,
│   │                        LearnedProfile, ShutterSafety, …
│   └── Engines/             SceneClassifier, StyleRecommender, AutoTuner, CoachEngine
├── Data/
│   ├── Persistence/         PreferenceEvent (@Model), PreferenceRepository
│   └── PhotoLibrarySaver    Saves into the “FrameMind” album
├── Analysis/
│   ├── LightingAnalyzer     Y-plane luma grid, histogram, backlight / low-light detection
│   ├── SceneAnalyzer        Apple Vision requests → SceneSnapshot
│   └── SceneAnalysisPipeline  Actor: throttle + serialise analysis
├── Camera/
│   ├── CameraSessionManager AVCaptureSession, hardware control, photo capture
│   ├── RotationObserver     AVCaptureDevice.RotationCoordinator + KVO
│   ├── CameraPreviewView    UIViewRepresentable preview
│   └── MotionLevelManager   CoreMotion gravity → roll / camera tilt
└── Features/
    ├── Camera/              CameraViewModel, CameraScreen, PermissionGateView
    │   ├── HUD/             TopBar, StyleSelector, AutoTuneStrip, CoachTip,
    │   │                    Feedback, BottomControls
    │   └── ViewfinderOverlayView  Grid, horizon, reticle, pose canvas, tap focus
    └── Sheets/              ProControlsSheet, LearnedStyleSheet
```

### Data flow

```
AVCaptureVideoDataOutput ──(~7 FPS, newest-only AsyncStream)──▶ SceneAnalysisPipeline (actor)
                                                                       │
                                                         SceneAnalyzer + LightingAnalyzer
                                                                       │
                                                                 SceneSnapshot
                                                                       ▼
SwiftUI ◀── @Observable CameraViewModel (@MainActor) ◀── AutoTuner / StyleRecommender / CoachEngine
                 │            │                  ▲
                 │            │                  └── CoreMotion (roll, tilt @ 20 Hz)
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
- `DetectFaceLandmarksRequest` → seeded with the rectangle observations to confirm landmarks and refine face angles.
- `DetectHumanBodyPoseRequest` → body joints (`HumanBodyPoseObservation.allJoints(in:)`) for up to 8 people. Bounding boxes are derived from confident joints.
- `DetectHumanBodyPose3DRequest` → optional, gated by depth capability (`supportedDepthDataFormats`, LiDAR, TrueDepth) and run every 4th analyzed frame.

`SceneAnalyzer` maps Vision values into domain models (`FaceInfo`, `SubjectPose`, `SceneSnapshot`). Vision space is **bottom-left, normalized, unmirrored**; that convention is preserved in the domain layer and converted only at the UI edge.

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

### 4. Style ranking (`StyleRecommender` + `LearnedProfile`)

Base scores come from the intent's ordered style list (1.0 / 0.78 / 0.60). Then the learned profile for that scene adds `affinity × 0.5` and `+0.12` for the stored favorite style. Affinities are normalized to −1...1 and built from:

| Event | Weight toward a style |
|---|---|
| Capture, 👍 | +1.5 |
| Capture, pending | +0.2 |
| Capture, 👎 | −1.0 |
| Style pill pick | +0.6 |

For EV and zoom preferences, only non-disliked captures count (liked × 1.5, pending × 0.5). A style with a strong affinity gets a `sparkles` marker in its pill. The scene's top pick auto-selects only when the intent first changes; a manual choice is respected until the scene itself changes.

### 5. Automatic camera tuning (`AutoTuner`)

The `AutoTuner` is a pure, stateful value type. It works in **display zoom** (1.0 = wide lens) and converts using `AVCaptureDevice.displayVideoZoomFactorMultiplier` inside the camera manager, so virtual multi-camera devices (triple / dual-wide) map cleanly onto familiar 1× / 1.5× / 2× numbers.

- **Zoom candidate:** style range + subject-size correction + 22% blend of the learned preferred zoom. Front camera zoom is capped at 1.55×. Clamped to the style range and hardware display-zoom bounds.
- **Exposure bias candidate:** +0.8 EV for dark subjects when backlit, +0.55...+0.9 EV in low light, −0.4 EV when overexposed, +0.4 EV when slightly dark, otherwise the style's subtle default. Blended 28% with the learned preferred EV and clamped to −1.5...+1.5 EV and hardware limits.
- **Focus / metering point:** primary face center (or the upper 15% of the body box), converted to top-left preview-normalized space with front-camera mirroring. The camera manager maps it through the preview layer's aspect-fill geometry and `captureDevicePointConverted(fromLayerPoint:)`, so it is correct at any orientation, zoom crop, or mirroring state.
- **Hysteresis:** on a style/intent/camera change, the new targets commit immediately. Otherwise zoom needs ≥ 0.08× change held for 1.2 s, EV needs ≥ 0.2 EV held for 0.8 s, and focus re-targets only after ≥ 0.07 normalized movement and at most once per 0.9 s. Targets are quantized to 0.05× and 0.1 EV.
- **Shutter safety:** `ShutterSafety` flags durations slower than 1/30 s; the HUD shows a warning badge and the coach prioritises a steady-hold tip.

Locks (`Zoom`, `Exposure`, `Focus`) and manual modes bypass the corresponding Auto-Tuner outputs. The HUD's slow-shutter warning reflects the actual hardware state regardless of AI mode.

### 6. Coaching (`CoachEngine` + `MotionLevelManager`)

`MotionLevelManager` reads `CMDeviceMotion.gravity` at 20 Hz and derives roll and camera tilt. The horizon line and angle tips use these values. `CoachEngine` picks the highest-priority candidate:

1. **Lighting** — backlit subject, slow shutter, low light, harsh shadows, clipped highlights, general underexposure.
2. **Angle** — horizon off by ≥ 3.2°, shooting down from above (> 22°), or shooting from below (< −20°).
3. **Framing** — step back for a full-body shot when feet are missing; group edge room; tight/loose headroom; subject too small; rule-of-thirds nudge.
4. **Pose** — square shoulders with a frontal face; level hips; gentle weight-shift suggestion.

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

### 8. Capture & learning loop

- **Capture:** `AVCapturePhotoOutput` with HEIF (HEVC) or JPEG; ProRAW (DNG) when `isAppleProRAWSupported`. `isAppleProRAWEnabled` is turned on before the session starts. Manual exposure requests `.speed` prioritization so the system honors custom shutter and ISO.
- **Saving:** `PhotoLibrarySaver` requests read/write Photos access on the first save, finds or creates the **FrameMind** album, adds the asset, and links it to the album in one `performChanges` call.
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

`.github/workflows/ios-build.yml` runs on `macos-15` with the latest stable Xcode:

1. Installs XcodeGen and generates `FrameMind.xcodeproj`.
2. Builds for the **generic iOS device SDK** with `CODE_SIGNING_ALLOWED=NO`.
3. Picks the first available iPhone simulator and runs all unit tests with coverage.
4. Uploads the `.xcresult` bundle as a workflow artifact.

---

## Tests

`FrameMindTests` contains 61 test methods across eight suites covering the logic that does not require camera hardware:

| Suite | What it verifies |
|---|---|
| `CoordinateMapperTests` | Y-flip, front-camera mirroring, aspect-fill cropping/centering, focus-point geometry, IoU |
| `SceneClassifierTests` | All seven intents, lighting precedence, composition score bounds |
| `LightingAnalyzerTests` | Low light, synthetic backlit grid, balanced, clipping, invalid grid, real `420f` pixel-buffer sampling |
| `AutoTunerTests` | First-commit values, zoom hysteresis + stability, learned EV blending, hardware clamp, front zoom cap, shutter risk, focus movement batching, mirrored focus |
| `CoachEngineTests` | Priority order, every tip family, first-tip stability, spike rejection, hold/cooldown switching, clearing hysteresis |
| `StyleRecommenderTests` | Base rankings, learned promotion, cross-scene isolation, limits |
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

This repository was generated in a Windows environment without Xcode or an iOS SDK. All Swift sources were syntax-parsed, and the project spec, workflow YAML, asset catalogs, and `Info.plist` were validated structurally. The GitHub Actions workflow (or any Mac with Xcode 16+) performs the authoritative Swift 6 type-check, device-SDK build, and unit test run. If a future SDK changes an AVFoundation or Vision signature, the CI log will point to the exact call site.

---

## Device notes & limitations

- **Physical iPhone required.** The Simulator has no camera, so onboarding shows a friendly “No camera is available” message and a retry button. Unit tests still run on the Simulator.
- **ProRAW** depends on the device and active camera. When unsupported, the ProRAW segment is hidden and the toggle is ignored. ProRAW captures are RAW-only DNGs (processed + RAW pairs are a straightforward extension of `makePhotoSettings`).
- **3D pose** is optional and only attempted when the active format supports depth or the device exposes LiDAR/TrueDepth hardware. It is scheduled every 4th analyzed frame and currently enriches the snapshot rather than driving Auto-Tune.
- **HEIF fallback:** if HEVC photo capture is unavailable, the manager falls back to JPEG while the format label may still read HEIF. Modern iPhones support HEVC.
- **Zoom UI** is capped at 8× for manual pinch/slider control even if the hardware allows more.
- **Auto exposure** cannot set a shutter speed directly without switching to custom exposure; the app warns about slow shutters rather than overriding the exposure system in AI mode. Use manual exposure to enforce a minimum shutter speed.
- **FrameMind is a still-photography camera.** Video recording, depth capture output, and cloud sync are intentionally out of scope.
- Front-camera photo output remains unmirrored (system default); the preview and all AI overlays are mirrored to match what you see.

---

## Contributing

Issues and pull requests are welcome. If you add a Vision request, camera control, or coaching rule:

1. Keep the pure logic in `Domain/Engines` and add tests in `FrameMindTests`.
2. Never call `AVCaptureSession` / `AVCaptureDevice` APIs outside `CameraSessionManager`'s session queue.
3. Clamp every hardware value to its documented range and unlock configuration with `defer`.
4. Keep AI output to **one tip** and avoid adding new sources of rapid UI churn.
5. Do not add network calls, third-party analytics, or remote model downloads — local-first is a core constraint.

---

## License

MIT © 2026 FrameMind contributors. See [LICENSE](LICENSE).

The app icon is generated by `Scripts/make_app_icon.ps1` (or replaced with your own artwork).
