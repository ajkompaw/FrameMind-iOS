#!/usr/bin/env python3
"""Compiles FrameMind's bundled photographer knowledge base.

Inputs:
  * Curated style weights, EV tables, looks, poses and aesthetic ideas (this file).
  * Aggregate statistics computed from the Unsplash Lite 1.4.0 dataset:
      - 25,000-photo EXIF/aspect metadata query (DuckDB over the public parquet shards)
      - 456-image keyword-sliced color sample (64 top-downloaded photos per theme)
    The source images are never redistributed. Only aggregates are written.

Run:
  python Tools/build_knowledge_base.py
"""
from __future__ import annotations

import json
from datetime import date
from pathlib import Path

from pose_library_extras import EXTRA_POSES, KEYFRAME_OVERRIDES, POSE_META

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "FrameMind" / "Resources" / "Knowledge" / "photographer_knowledge.json"

# ---------------------------------------------------------------------------
# Sources (real datasets, photographer guides and trend reports)
# ---------------------------------------------------------------------------
SOURCES = [
    {
        "id": "unsplash_lite",
        "title": "Unsplash Lite Dataset 1.4.0",
        "author": "Unsplash and 25,000 contributing photographers",
        "year": "2024",
        "url": "https://github.com/unsplash/datasets",
        "kind": "open_dataset",
        "license": "Unsplash Dataset Terms - Lite dataset: commercial and non-commercial use; images are not redistributed",
        "usedFor": "Real-world EXIF, aspect-ratio and color-tone statistics behind style EV/zoom priors, look recipes and aesthetic ideas.",
    },
    {
        "id": "fivek",
        "title": "MIT-Adobe FiveK Dataset",
        "author": "Vladimir Bychkovsky, Sylvain Paris, Eric Chan, Fredo Durand (MIT CSAIL / Adobe)",
        "year": "2011",
        "url": "https://data.csail.mit.edu/graphics/fivek/",
        "kind": "open_dataset",
        "license": "Adobe and Adobe-MIT research licenses; dataset itself is not redistributed",
        "usedFor": "Tone and exposure philosophy for the EV tables and looks: protect highlights, lift shadows, aim for natural contrast.",
    },
    {
        "id": "ava",
        "title": "AVA: A Large-Scale Database for Aesthetic Visual Analysis",
        "author": "Naila Murray, Luca Marchesotti, Florent Perronnin (CVPR)",
        "year": "2012",
        "url": "https://ieeexplore.ieee.org/document/6247954",
        "kind": "research_dataset",
        "license": "Research dataset; not redistributed",
        "usedFor": "Aesthetic style vocabulary (rule of thirds, grain, silhouettes, soft focus, shallow depth of field, etc.) and multi-dimensional style scoring.",
    },
    {
        "id": "hsm_pose",
        "title": "PHOT-220 Lesson 4 - Posing fundamentals: body, weight and hands",
        "author": "HSM University",
        "year": "2026",
        "url": "https://hsmuniversity.org/us/course/phot-220-portrait-photography/lesson-4-posing-fundamentals-body-weight-and-hands",
        "kind": "photographer_guide",
        "license": "Public educational lesson; summarized and paraphrased, not copied",
        "usedFor": "Pose plans and cues: 30-45 degree body angle, weight on the back foot, S-curve, space between arms and torso, hands with a job, full-length camera height.",
    },
    {
        "id": "slr_pose",
        "title": "Simple Posing Guide for Natural and Authentic Portraits",
        "author": "Pye Jirsa, SLR Lounge",
        "year": "2022",
        "url": "https://www.slrlounge.com/simple-posing-guide-for-natural-authentic-portraits/",
        "kind": "photographer_guide",
        "license": "Public article; summarized and paraphrased",
        "usedFor": "Natural movement cues, hand placement, staggering subjects toward the light, candid direction.",
    },
    {
        "id": "adobe_golden",
        "title": "When is golden hour & how to do golden hour photography",
        "author": "Adobe Creative Cloud - photographers Jenn Byrne, Tina Tryforos, Steve Schwindt, David Green",
        "year": "2024",
        "url": "https://www.adobe.com/creativecloud/photography/technique/golden-hour.html",
        "kind": "photographer_guide",
        "license": "Public article; summarized and paraphrased",
        "usedFor": "Golden-hour light quality, backlight exposure balance, lifting shadows and pulling highlights, fill light.",
    },
    {
        "id": "nikon_golden",
        "title": "How to make the most of golden hour with backlighting",
        "author": "Nikon - landscape photographer Scott Antcliffe",
        "year": "2024",
        "url": "https://www.nikon.co.uk/en_GB/learn-and-explore/magazine/tips-and-tricks/make-the-most-of-golden-hour-with-backlighting",
        "kind": "photographer_guide",
        "license": "Public article; summarized and paraphrased",
        "usedFor": "Backlit exposure choices: exposure compensation, metering discipline, low ISO, silhouette vs subject-balanced exposure.",
    },
    {
        "id": "stills_2026",
        "title": "Stills 2026 Trends Report - photography trends summary",
        "author": "Stills / Tom May, Creative Boom",
        "year": "2026",
        "url": "https://creativeboom.com/insight/stills-trends-report-demonstrates-how-bold-human-centred-design-is-defining-2026/",
        "kind": "trend_report",
        "license": "Public article; summarized and paraphrased",
        "usedFor": "Direct flash, grunge and grain, distorted wide-angle, sensory storytelling and human-centred imperfection for aesthetic ideas and looks.",
    },
    {
        "id": "mavie_2026",
        "title": "Gen Z Photo Trends 2026: Viral Instagram Aesthetics, Poses & Digicam Vibes",
        "author": "Mavie Collective",
        "year": "2026",
        "url": "https://maviecollective.in/blogs/journal/gen-z-photo-trends-2026",
        "kind": "trend_report",
        "license": "Public article; summarized and paraphrased",
        "usedFor": "Digicam and direct-flash looks, photo dumps, candid movement poses, detail shots and imperfect frames.",
    },
    {
        "id": "coco_2017",
        "title": "COCO 2017 person_keypoints + captions annotations",
        "author": "COCO Consortium (Tsung-Yi Lin et al.)",
        "year": "2017",
        "url": "https://cocodataset.org/#download",
        "kind": "open_dataset",
        "license": "Annotations CC BY 4.0; images were not downloaded or redistributed",
        "usedFor": "Real pose/context supervision for the bundled PoseContextRanker Core ML model: 17-joint person poses paired with caption-derived environment buckets. Only annotations are used; no COCO images ship with the app.",
    },
]

# Trained model card is filled from Training/artifacts/metrics.json in main().
METRICS_PATH = ROOT / "Training" / "artifacts" / "metrics.json"

# ---------------------------------------------------------------------------
# Dataset evidence (aggregates computed from real datasets)
# ---------------------------------------------------------------------------
DATASET_EVIDENCE = [
    {
        "id": "unsplash_exif_25k",
        "sourceID": "unsplash_lite",
        "summary": "All 25,000 Unsplash Lite photos queried for EXIF, orientation and caption themes: 21,394 photos carry focal length, 21,340 aperture and 21,758 ISO. Portrait-orientation share is 43.5%, landscape 54.8%, square 1.7%.",
        "metrics": {
            "photos": 25000,
            "photosWithFocalLength": 21394,
            "photosWithAperture": 21340,
            "photosWithISO": 21758,
            "portraitOrientationShare": 0.4348,
            "landscapeShare": 0.548,
            "squareShare": 0.0172,
            "medianFocalLengthMM": 43.0,
            "medianAperture": 4.0,
            "medianISO": 200,
            "portraitThemeCount": 3267,
            "portraitThemePortraitShare": 0.51,
            "portraitThemeMedianFocalMM": 35.0,
            "portraitThemeMedianAperture": 2.8,
            "portraitThemeMedianISO": 200,
            "goldenHourThemeCount": 929,
            "goldenHourThemeMedianFocalMM": 45.0,
            "goldenHourThemeMedianAperture": 5.0,
            "goldenHourThemeMedianISO": 160,
            "nightThemeCount": 1011,
            "nightThemeMedianISO": 800,
            "nightThemeMedianFocalMM": 24.0,
            "streetThemeCount": 293,
            "streetThemeMedianFocalMM": 28.0,
        },
    },
    {
        "id": "unsplash_tone_slices",
        "sourceID": "unsplash_lite",
        "summary": "Tone sample of 456 top-downloaded photos (64 per keyword slice, 57 for minimal), analyzed at 128px for mean luma, median contrast, saturation and warmth. Golden-hour slices skew warm and bright; minimal slices are bright and low-saturation; night slices are darker, cooler and more saturated.",
        "metrics": {
            "imagesSampled": 456,
            "goldenHourSamples": 64,
            "goldenHourMeanLuma": 0.455,
            "goldenHourMedianContrast": 0.2,
            "goldenHourMedianSaturation": 0.364,
            "goldenHourMedianWarmth": 0.064,
            "minimalSamples": 57,
            "minimalMeanLuma": 0.739,
            "minimalMedianContrast": 0.17,
            "minimalMedianSaturation": 0.079,
            "minimalMedianWarmth": 0.016,
            "nightSamples": 64,
            "nightMeanLuma": 0.297,
            "nightMedianContrast": 0.143,
            "nightMedianSaturation": 0.38,
            "nightMedianWarmth": -0.037,
            "portraitSamples": 64,
            "portraitMeanLuma": 0.437,
            "portraitMedianSaturation": 0.296,
            "portraitMedianWarmth": 0.01,
            "popularOverallSamples": 80,
            "popularOverallMeanLuma": 0.446,
            "popularOverallMedianContrast": 0.183,
            "popularOverallMedianSaturation": 0.376,
            "popularOverallMedianWarmth": -0.007,
        },
    },
    {
        "id": "fivek_scale",
        "sourceID": "fivek",
        "summary": "MIT-Adobe FiveK pairs 5,000 RAW photographs with 25,000 retouched outputs from five trained photo retouchers (Expert A-E). It anchors the principle of natural global tone adjustment: recover highlights and open shadows instead of clipping.",
        "metrics": {
            "rawPhotos": 5000,
            "expertRetouchers": 5,
            "retouchedImages": 25000,
        },
    },
    {
        "id": "ava_scale",
        "sourceID": "ava",
        "summary": "AVA contains more than 250,000 rated photographs with 66 semantic tags and 14 photographic style tags. It grounds the multi-dimensional aesthetic vocabulary used for style labels and idea categories.",
        "metrics": {
            "images": 250000,
            "semanticTags": 66,
            "styleTags": 14,
        },
    },
]

# ---------------------------------------------------------------------------
# Style weights: intent -> [style: base score]
# ---------------------------------------------------------------------------
INTENT_STYLE_WEIGHTS = {
    "PORTRAIT_CLOSEUP": {
        "cleanHeadshot": 1.00, "softMinimal": 0.95, "cinematicHalfBody": 0.86,
        "goldenHour": 0.80, "y2kFlash": 0.74, "candid": 0.68, "moodyCinema": 0.62,
        "filmDiary": 0.56, "lowLight": 0.52, "ruleOfThirds": 0.42, "street": 0.34,
        "fullBody": 0.20, "group": 0.14,
    },
    "PORTRAIT_HALF": {
        "cinematicHalfBody": 0.98, "softMinimal": 0.94, "candid": 0.90,
        "goldenHour": 0.87, "filmDiary": 0.82, "ruleOfThirds": 0.76, "moodyCinema": 0.70,
        "y2kFlash": 0.64, "cleanHeadshot": 0.58, "lowLight": 0.50, "street": 0.45,
        "fullBody": 0.25, "group": 0.20,
    },
    "PORTRAIT_FULL": {
        "fullBody": 0.98, "street": 0.91, "filmDiary": 0.88, "candid": 0.85,
        "ruleOfThirds": 0.82, "goldenHour": 0.80, "y2kFlash": 0.74, "moodyCinema": 0.68,
        "softMinimal": 0.62, "cinematicHalfBody": 0.55, "lowLight": 0.46,
        "cleanHeadshot": 0.36, "group": 0.20,
    },
    "GROUP_SHOT": {
        "group": 1.00, "candid": 0.92, "y2kFlash": 0.86, "filmDiary": 0.80,
        "goldenHour": 0.74, "ruleOfThirds": 0.70, "softMinimal": 0.66,
        "cinematicHalfBody": 0.62, "fullBody": 0.56, "moodyCinema": 0.50,
        "lowLight": 0.44, "street": 0.40, "cleanHeadshot": 0.32,
    },
    "LOW_LIGHT_SCENE": {
        "lowLight": 0.98, "moodyCinema": 0.90, "y2kFlash": 0.88, "filmDiary": 0.82,
        "goldenHour": 0.62, "candid": 0.60, "cinematicHalfBody": 0.56, "street": 0.48,
        "ruleOfThirds": 0.42, "softMinimal": 0.38, "cleanHeadshot": 0.36,
        "group": 0.30, "fullBody": 0.26,
    },
    "BACKLIT_SUBJECT": {
        "goldenHour": 0.98, "candid": 0.90, "cinematicHalfBody": 0.86, "filmDiary": 0.80,
        "softMinimal": 0.70, "ruleOfThirds": 0.68, "moodyCinema": 0.66, "y2kFlash": 0.58,
        "cleanHeadshot": 0.56, "lowLight": 0.52, "street": 0.46, "fullBody": 0.40,
        "group": 0.34,
    },
    "GENERAL": {
        "ruleOfThirds": 0.95, "street": 0.90, "goldenHour": 0.90, "filmDiary": 0.84,
        "softMinimal": 0.82, "moodyCinema": 0.74, "candid": 0.72, "y2kFlash": 0.58,
        "lowLight": 0.50, "cinematicHalfBody": 0.50, "fullBody": 0.45,
        "cleanHeadshot": 0.40, "group": 0.35,
    },
}

# ---------------------------------------------------------------------------
# Looks (Core Image filter recipes)
# ---------------------------------------------------------------------------
def recipe(ev=0.0, brightness=0.0, contrast=1.0, saturation=1.0, vibrance=0.0,
           warmth=0.0, tint=0.0, bloom=0.0, grain=0.0, vignette=0.0, fade=0.0):
    return {
        "exposureEV": ev, "brightness": brightness, "contrast": contrast,
        "saturation": saturation, "vibrance": vibrance, "warmth": warmth,
        "tint": tint, "bloom": bloom, "grain": grain, "vignette": vignette, "fade": fade,
    }

LOOKS = [
    {
        "id": "look_clean_headshot", "name": "Clean Headshot", "style": "cleanHeadshot",
        "vibe": "Crisp skin, quiet background, natural color", "symbol": "person.crop.square",
        "swatch": ["#F3E9DD", "#D9C3AE", "#6B4F43"],
        "recipe": recipe(ev=0.10, brightness=0.02, contrast=1.05, saturation=0.96, vibrance=0.08, warmth=0.10, tint=0.01, bloom=0.04, grain=0.02, vignette=0.08),
        "sourceIDs": ["unsplash_lite", "fivek", "ava"],
        "note": "Real portrait-slice EXIF centers on a fast lens and low ISO; tone is kept close to neutral with a gentle warm bias.",
    },
    {
        "id": "look_cinematic_half", "name": "Cinematic Half-Body", "style": "cinematicHalfBody",
        "vibe": "Warm skin, cool shadows, gentle vignette", "symbol": "film",
        "swatch": ["#F3C98B", "#B36B4B", "#22333B"],
        "recipe": recipe(ev=0.0, brightness=0.0, contrast=1.12, saturation=0.92, vibrance=0.05, warmth=0.06, tint=-0.02, bloom=0.10, grain=0.08, vignette=0.22, fade=0.04),
        "sourceIDs": ["fivek", "ava", "unsplash_lite"],
        "note": "Moderate contrast and a soft vignette follow FiveK-style natural tone while keeping highlights protected.",
    },
    {
        "id": "look_candid", "name": "Candid Warmth", "style": "candid",
        "vibe": "Natural warmth, soft contrast, almost untouched", "symbol": "camera.fill",
        "swatch": ["#F4E3D0", "#D7B899", "#85705F"],
        "recipe": recipe(ev=0.05, brightness=0.01, contrast=1.03, saturation=0.97, vibrance=0.06, warmth=0.05, bloom=0.04, grain=0.05, vignette=0.10, fade=0.02),
        "sourceIDs": ["slr_pose", "unsplash_lite", "fivek"],
        "note": "A near-neutral grade so movement and expression stay the focus.",
    },
    {
        "id": "look_rule_of_thirds", "name": "Balanced Daylight", "style": "ruleOfThirds",
        "vibe": "Clean daylight color with gentle vibrance", "symbol": "grid",
        "swatch": ["#DCEBF2", "#A8C6D4", "#4F6C7A"],
        "recipe": recipe(ev=0.0, contrast=1.05, vibrance=0.12, grain=0.03, vignette=0.10),
        "sourceIDs": ["ava", "unsplash_lite"],
        "note": "A light hand: composition is the subject, not color grading.",
    },
    {
        "id": "look_street", "name": "Street Contrast", "style": "street",
        "vibe": "Cool, gritty, high-contrast city light", "symbol": "building.2.fill",
        "swatch": ["#D9DDE0", "#6E7B85", "#1E252B"],
        "recipe": recipe(ev=0.0, brightness=-0.02, contrast=1.18, saturation=0.82, vibrance=0.04, warmth=-0.08, grain=0.12, vignette=0.24, fade=0.03),
        "sourceIDs": ["ava", "unsplash_lite", "stills_2026"],
        "note": "Street-slice photos skew wide (median 28mm) and neutral in tone; the look answers with cooler color and deeper edges.",
    },
    {
        "id": "look_low_light", "name": "Afterglow", "style": "lowLight",
        "vibe": "Lifted shadows, cool ambience, controlled glow", "symbol": "moon.stars.fill",
        "swatch": ["#C9D6E8", "#63769B", "#1B2233"],
        "recipe": recipe(ev=0.15, brightness=0.03, contrast=1.04, saturation=0.90, vibrance=0.05, warmth=-0.02, tint=0.02, bloom=0.18, grain=0.14, vignette=0.18, fade=0.05),
        "sourceIDs": ["unsplash_lite", "fivek"],
        "note": "Night-slice photos are darker (mean luma 0.30) and more saturated; this look lifts shadows and adds soft highlight bloom instead of crushing blacks.",
    },
    {
        "id": "look_full_body", "name": "Clean Full-Length", "style": "fullBody",
        "vibe": "Even color, light contrast, clean silhouette", "symbol": "figure.walk",
        "swatch": ["#E7E2DA", "#B9C2B4", "#596357"],
        "recipe": recipe(ev=0.0, contrast=1.05, saturation=0.98, vibrance=0.08, warmth=0.02, bloom=0.04, grain=0.03, vignette=0.10),
        "sourceIDs": ["hsm_pose", "unsplash_lite"],
        "note": "Color stays out of the way so silhouette and line read clearly.",
    },
    {
        "id": "look_group", "name": "Bright Group", "style": "group",
        "vibe": "Open shadows, lively color, even skin", "symbol": "person.3.fill",
        "swatch": ["#FFF1C9", "#9ED0C4", "#345B63"],
        "recipe": recipe(ev=0.08, brightness=0.02, contrast=1.03, saturation=1.0, vibrance=0.12, warmth=0.05, bloom=0.04, grain=0.02, vignette=0.06),
        "sourceIDs": ["unsplash_lite", "fivek", "slr_pose"],
        "note": "A small lift keeps a range of skin tones and clothing colors open and lively.",
    },
    {
        "id": "look_golden_hour", "name": "Golden Hour", "style": "goldenHour",
        "vibe": "Sun-warmed highlights, lifted glow, creamy color", "symbol": "sun.haze.fill",
        "swatch": ["#FFE08A", "#F6A756", "#7B4636"],
        "recipe": recipe(ev=0.08, contrast=1.05, saturation=1.04, vibrance=0.18, warmth=0.38, tint=0.04, bloom=0.50, grain=0.08, vignette=0.12, fade=0.05),
        "sourceIDs": ["adobe_golden", "nikon_golden", "unsplash_lite", "stills_2026"],
        "note": "Calibrated to the warm golden-hour sample (median warmth +0.064) and Adobe/Nikon guidance to keep highlights soft with a lifted glow.",
    },
    {
        "id": "look_soft_minimal", "name": "Soft Minimal", "style": "softMinimal",
        "vibe": "High-key, low-saturation, calm and airy", "symbol": "circle.lefthalf.filled",
        "swatch": ["#FBF7F0", "#E7DDD0", "#B9AFA2"],
        "recipe": recipe(ev=0.18, brightness=0.04, contrast=0.96, saturation=0.82, vibrance=0.04, warmth=0.05, tint=0.02, bloom=0.10, grain=0.02, fade=0.08),
        "sourceIDs": ["unsplash_lite", "fivek", "ava"],
        "note": "Minimal-tagged Unsplash photos are bright (mean luma 0.74) and very low-saturation (median 0.08); the recipe lowers contrast and pulls color back.",
    },
    {
        "id": "look_film_diary", "name": "Film Diary", "style": "filmDiary",
        "vibe": "Faded blacks, warm highlights, visible grain", "symbol": "camera.filters",
        "swatch": ["#F1DDB8", "#B78C67", "#3C4A3D"],
        "recipe": recipe(ev=0.05, contrast=0.94, saturation=0.90, vibrance=0.0, warmth=0.20, tint=0.03, bloom=0.10, grain=0.58, vignette=0.16, fade=0.22),
        "sourceIDs": ["mavie_2026", "stills_2026", "ava", "unsplash_lite"],
        "note": "A faded, grainy nod to the 2026 film-diary/photo-dump trend; FiveK-style low-contrast tone keeps it photographic.",
    },
    {
        "id": "look_moody_cinema", "name": "Moody Cinema", "style": "moodyCinema",
        "vibe": "Deep contrast, cool shadows, amber skin", "symbol": "clapperboard.fill",
        "swatch": ["#F0B27A", "#3D5A5E", "#101820"],
        "recipe": recipe(ev=-0.08, brightness=-0.02, contrast=1.14, saturation=0.92, vibrance=0.04, warmth=0.04, tint=-0.02, bloom=0.08, grain=0.12, vignette=0.30, fade=0.04),
        "sourceIDs": ["stills_2026", "ava", "unsplash_lite", "fivek"],
        "note": "Slightly lower exposure and stronger edge falloff echo night-slice darkness without crushing faces.",
    },
    {
        "id": "look_y2k_flash", "name": "Y2K Flash", "style": "y2kFlash",
        "vibe": "Hard flash, cool digicam color, grain and vignette", "symbol": "bolt.fill",
        "swatch": ["#E9FBFF", "#7BC8E8", "#1B1F3B"],
        "recipe": recipe(ev=0.02, brightness=0.02, contrast=1.24, saturation=0.94, vibrance=0.10, warmth=-0.16, tint=-0.03, bloom=0.22, grain=0.42, vignette=0.28, fade=0.0),
        "sourceIDs": ["mavie_2026", "stills_2026", "unsplash_lite"],
        "note": "Direct-flash and digicam trends translated to a cool, punchy, grainy grade with a bright center and darker edges.",
    },
]

# ---------------------------------------------------------------------------
# Style priors: EV table by lighting, zoom range, default look, pose ideas
# ---------------------------------------------------------------------------
def ev(bal, low, back, harsh, over, under):
    return {"balanced": bal, "lowLight": low, "backlit": back, "harsh": harsh, "overexposed": over, "underexposed": under}

STYLE_PRIORS = [
    {
        "style": "cleanHeadshot", "lightingEV": ev(0.25, 0.45, 0.70, 0.10, -0.45, 0.40),
        "zoomRange": [1.7, 2.6], "lookID": "look_clean_headshot",
        "poseIDs": ["chinDown", "overShoulder", "triangle"],
        "sourceIDs": ["hsm_pose", "ava", "unsplash_lite"],
        "note": "Portrait-tagged photos favor a fast lens and low ISO; keep skin clean and slightly warm with +0.25 EV in even light.",
    },
    {
        "style": "cinematicHalfBody", "lightingEV": ev(0.15, 0.45, 0.65, 0.05, -0.40, 0.35),
        "zoomRange": [1.3, 1.9], "lookID": "look_cinematic_half",
        "poseIDs": ["overShoulder", "triangle", "chinDown"],
        "sourceIDs": ["fivek", "ava", "unsplash_lite"],
        "note": "Waist-up storytelling with a modest lift, protected highlights and a subtle vignette.",
    },
    {
        "style": "candid", "lightingEV": ev(0.10, 0.40, 0.60, 0.05, -0.35, 0.30),
        "zoomRange": [1.0, 1.35], "lookID": "look_candid",
        "poseIDs": ["midLaugh", "walking", "cafeCandid"],
        "sourceIDs": ["slr_pose", "mavie_2026", "unsplash_lite"],
        "note": "Movement-first. Stay wide enough to keep context and avoid interrupting the moment.",
    },
    {
        "style": "ruleOfThirds", "lightingEV": ev(0.10, 0.40, 0.55, 0.05, -0.35, 0.30),
        "zoomRange": [1.0, 1.3], "lookID": "look_rule_of_thirds",
        "poseIDs": ["triangle", "walking", "leaning"],
        "sourceIDs": ["ava", "hsm_pose", "unsplash_lite"],
        "note": "Composition-led framing with restrained color; place the subject on a third and let negative space work.",
    },
    {
        "style": "street", "lightingEV": ev(0.05, 0.45, 0.45, 0.0, -0.40, 0.25),
        "zoomRange": [1.0, 1.45], "lookID": "look_street",
        "poseIDs": ["walking", "leaning", "wideStance"],
        "sourceIDs": ["stills_2026", "unsplash_lite", "ava"],
        "note": "Wide-to-normal street-slice photos (median 28mm) favor context, graphic lines and cool contrast.",
    },
    {
        "style": "lowLight", "lightingEV": ev(0.10, 0.70, 0.55, 0.05, -0.45, 0.45),
        "zoomRange": [1.0, 1.2], "lookID": "look_low_light",
        "poseIDs": ["leaning", "cafeCandid", "chinDown"],
        "sourceIDs": ["unsplash_lite", "fivek", "nikon_golden"],
        "note": "Stay near 1x to gather light; night photos use much higher ISO, so avoid extra zoom and favor steady poses.",
    },
    {
        "style": "fullBody", "lightingEV": ev(0.10, 0.40, 0.55, 0.0, -0.35, 0.30),
        "zoomRange": [1.0, 1.08], "lookID": "look_full_body",
        "poseIDs": ["walking", "handsPockets", "triangle"],
        "sourceIDs": ["hsm_pose", "unsplash_lite", "ava"],
        "note": "Full-length posing guidance: weight on the back leg, a little space at the waist, camera around waist-to-eye height.",
    },
    {
        "style": "group", "lightingEV": ev(0.20, 0.45, 0.65, 0.05, -0.40, 0.35),
        "zoomRange": [1.0, 1.12], "lookID": "look_group",
        "poseIDs": ["midLaugh", "walking", "triangle"],
        "sourceIDs": ["slr_pose", "unsplash_lite", "fivek"],
        "note": "Keep everyone in frame at ~1x, expose for faces and favor interaction prompts over stiff rows.",
    },
    {
        "style": "goldenHour", "lightingEV": ev(0.15, 0.40, 0.55, 0.05, -0.50, 0.25),
        "zoomRange": [1.1, 1.6], "lookID": "look_golden_hour",
        "poseIDs": ["overShoulder", "triangle", "walking"],
        "sourceIDs": ["adobe_golden", "nikon_golden", "unsplash_lite"],
        "note": "Golden-hour photographers balance a glowing background against a readable face: modest +EV, no blown skin, a little bloom.",
    },
    {
        "style": "softMinimal", "lightingEV": ev(0.35, 0.55, 0.60, 0.15, -0.40, 0.45),
        "zoomRange": [1.2, 1.8], "lookID": "look_soft_minimal",
        "poseIDs": ["triangle", "chinDown", "cafeCandid"],
        "sourceIDs": ["unsplash_lite", "fivek", "ava"],
        "note": "Minimal-sample evidence is bright and low-saturation; open the exposure and keep gestures small.",
    },
    {
        "style": "filmDiary", "lightingEV": ev(0.10, 0.45, 0.50, 0.0, -0.30, 0.30),
        "zoomRange": [1.0, 1.5], "lookID": "look_film_diary",
        "poseIDs": ["walking", "cafeCandid", "overShoulder"],
        "sourceIDs": ["mavie_2026", "stills_2026", "unsplash_lite"],
        "note": "Photo-dump variety over one perfect frame: mixed distances, movement, grain and slightly lifted blacks.",
    },
    {
        "style": "moodyCinema", "lightingEV": ev(-0.15, 0.30, 0.35, -0.05, -0.50, 0.15),
        "zoomRange": [1.15, 1.75], "lookID": "look_moody_cinema",
        "poseIDs": ["overShoulder", "leaning", "chinDown"],
        "sourceIDs": ["stills_2026", "fivek", "unsplash_lite"],
        "note": "Darker, moodier framing with deliberate edge falloff; keep faces metered and avoid under-exposing skin.",
    },
    {
        "style": "y2kFlash", "lightingEV": ev(-0.05, 0.35, 0.40, -0.05, -0.50, 0.20),
        "zoomRange": [1.0, 1.3], "lookID": "look_y2k_flash",
        "poseIDs": ["wideStance", "overShoulder", "handsPockets"],
        "sourceIDs": ["mavie_2026", "stills_2026", "unsplash_lite"],
        "note": "Direct flash is part of the look: stay close, keep the background darker and allow cooler, grainier color.",
    },
]

# ---------------------------------------------------------------------------
# Pose library (normalized top-left frame coordinates)
# ---------------------------------------------------------------------------
def kp(x, y):
    return {"x": x, "y": y}

POSES = [
    {
        "id": "triangle", "name": "The Triangle", "vibe": "Classic, flattering, a little editorial",
        "symbol": "figure.arms.open",
        "bestFor": ["PORTRAIT_HALF", "PORTRAIT_FULL", "BACKLIT_SUBJECT", "LOW_LIGHT_SCENE"],
        "styles": ["cinematicHalfBody", "softMinimal", "goldenHour", "filmDiary", "fullBody"],
        "instruction": "Angle the body 30-45 degrees, put weight on the back foot, and rest one hand on the hip so the arm makes a triangle with the waist.",
        "coachingCue": "Weight on the back foot, one hand on the hip - make a triangle.",
        "cameraHint": "Shoot from chest height with the subject on a third line.",
        "avoid": "Letting the arm press flat against the torso or squaring both shoulders to the lens.",
        "keypoints": {
            "nose": kp(0.48, 0.10), "neck": kp(0.50, 0.18),
            "leftShoulder": kp(0.42, 0.25), "rightShoulder": kp(0.58, 0.24),
            "leftElbow": kp(0.37, 0.38), "leftWrist": kp(0.40, 0.52),
            "rightElbow": kp(0.74, 0.33), "rightWrist": kp(0.59, 0.49),
            "leftHip": kp(0.44, 0.51), "rightHip": kp(0.59, 0.50), "root": kp(0.51, 0.50),
            "leftKnee": kp(0.46, 0.72), "rightKnee": kp(0.55, 0.70),
            "leftAnkle": kp(0.47, 0.93), "rightAnkle": kp(0.60, 0.92),
        },
        "sourceIDs": ["hsm_pose", "slr_pose"],
    },
    {
        "id": "overShoulder", "name": "Over-the-Shoulder", "vibe": "Cinematic, quiet, lots of eye contact",
        "symbol": "person.crop.circle",
        "bestFor": ["PORTRAIT_HALF", "PORTRAIT_CLOSEUP", "BACKLIT_SUBJECT", "LOW_LIGHT_SCENE"],
        "styles": ["cinematicHalfBody", "goldenHour", "moodyCinema", "filmDiary", "y2kFlash"],
        "instruction": "Turn the body about 45 degrees away from the camera, then bring the face back over the near shoulder. Keep the near arm softly bent.",
        "coachingCue": "Turn the shoulders away, then look back over the shoulder.",
        "cameraHint": "Place the near eye on the upper third grid line.",
        "avoid": "Hunching the shoulder toward the ear; keep the neck long and relaxed.",
        "keypoints": {
            "nose": kp(0.56, 0.11), "neck": kp(0.52, 0.18),
            "leftShoulder": kp(0.44, 0.25), "rightShoulder": kp(0.59, 0.26),
            "leftElbow": kp(0.39, 0.38), "leftWrist": kp(0.44, 0.50),
            "rightElbow": kp(0.64, 0.40), "rightWrist": kp(0.57, 0.54),
            "leftHip": kp(0.45, 0.51), "rightHip": kp(0.58, 0.51), "root": kp(0.52, 0.51),
            "leftKnee": kp(0.47, 0.72), "rightKnee": kp(0.55, 0.71),
            "leftAnkle": kp(0.48, 0.93), "rightAnkle": kp(0.59, 0.92),
        },
        "sourceIDs": ["mavie_2026", "hsm_pose", "slr_pose"],
    },
    {
        "id": "chinDown", "name": "Chin Down, Eyes Up", "vibe": "Soft, focused, instant jawline",
        "symbol": "person.crop.square",
        "bestFor": ["PORTRAIT_CLOSEUP", "PORTRAIT_HALF", "LOW_LIGHT_SCENE"],
        "styles": ["cleanHeadshot", "softMinimal", "moodyCinema", "cinematicHalfBody"],
        "instruction": "Ask for a small nod: chin slightly down and forward, eyes back up to the lens. One hand can lightly touch the collar or hair.",
        "coachingCue": "Chin slightly down, eyes up - it softens the jawline.",
        "cameraHint": "Shoot at or just above eye level with a longer crop (1.5x-2x).",
        "avoid": "Tilting the chin too far down; the eyes should stay visible and bright.",
        "keypoints": {
            "nose": kp(0.50, 0.16), "neck": kp(0.50, 0.24),
            "leftShoulder": kp(0.38, 0.30), "rightShoulder": kp(0.62, 0.30),
            "leftElbow": kp(0.33, 0.48), "leftWrist": kp(0.43, 0.43),
            "rightElbow": kp(0.68, 0.48), "rightWrist": kp(0.63, 0.58),
            "leftHip": kp(0.42, 0.58), "rightHip": kp(0.58, 0.58), "root": kp(0.50, 0.58),
        },
        "sourceIDs": ["hsm_pose", "slr_pose", "ava"],
    },
    {
        "id": "walking", "name": "The Walk", "vibe": "Candid, effortless, photo-dump energy",
        "symbol": "figure.walk",
        "bestFor": ["PORTRAIT_FULL", "PORTRAIT_HALF", "GENERAL", "GROUP_SHOT"],
        "styles": ["candid", "street", "filmDiary", "fullBody", "goldenHour"],
        "instruction": "Have the subject walk slowly toward or across the camera. Capture mid-stride, arms swinging naturally, eyes ahead or toward a friend.",
        "coachingCue": "Walk slowly past the lens - shoot mid-step, not standing still.",
        "cameraHint": "Keep the shutter brisk, or brace the phone for low light.",
        "avoid": "Counting to three; it creates a stiff pose. Direct a real slow walk instead.",
        "keypoints": {
            "nose": kp(0.50, 0.10), "neck": kp(0.50, 0.18),
            "leftShoulder": kp(0.42, 0.24), "rightShoulder": kp(0.58, 0.24),
            "leftElbow": kp(0.36, 0.36), "leftWrist": kp(0.33, 0.47),
            "rightElbow": kp(0.66, 0.35), "rightWrist": kp(0.69, 0.44),
            "leftHip": kp(0.44, 0.50), "rightHip": kp(0.56, 0.50), "root": kp(0.50, 0.50),
            "leftKnee": kp(0.40, 0.70), "leftAnkle": kp(0.34, 0.90),
            "rightKnee": kp(0.60, 0.68), "rightAnkle": kp(0.66, 0.88),
        },
        "sourceIDs": ["hsm_pose", "slr_pose", "mavie_2026"],
    },
    {
        "id": "leaning", "name": "The Lean", "vibe": "Relaxed, street, cool without trying",
        "symbol": "figure.stand",
        "bestFor": ["PORTRAIT_FULL", "PORTRAIT_HALF", "LOW_LIGHT_SCENE", "GENERAL"],
        "styles": ["street", "filmDiary", "candid", "moodyCinema", "y2kFlash"],
        "instruction": "Lean a shoulder against a wall, rail or car, prop one arm on the surface, and bend the front knee. Keep space between the torso and the support.",
        "coachingCue": "Lean into the wall, bend the front knee, drop one shoulder.",
        "cameraHint": "A slight low angle makes the stance feel taller and more confident.",
        "avoid": "Melting into the wall; the subject should look supported, not slumped.",
        "keypoints": {
            "nose": kp(0.50, 0.12), "neck": kp(0.52, 0.19),
            "leftShoulder": kp(0.44, 0.25), "rightShoulder": kp(0.60, 0.25),
            "leftElbow": kp(0.32, 0.33), "leftWrist": kp(0.24, 0.30),
            "rightElbow": kp(0.66, 0.40), "rightWrist": kp(0.55, 0.52),
            "leftHip": kp(0.45, 0.52), "rightHip": kp(0.58, 0.52), "root": kp(0.51, 0.52),
            "leftKnee": kp(0.47, 0.73), "leftAnkle": kp(0.45, 0.93),
            "rightKnee": kp(0.62, 0.70), "rightAnkle": kp(0.70, 0.82),
        },
        "sourceIDs": ["hsm_pose", "stills_2026"],
    },
    {
        "id": "wideStance", "name": "0.5x Wide Stance", "vibe": "Bold, streetwear, main-character energy",
        "symbol": "arrow.up.left.and.arrow.down.right",
        "bestFor": ["PORTRAIT_FULL", "GENERAL"],
        "styles": ["street", "y2kFlash", "fullBody", "candid"],
        "instruction": "Drop the phone to waist height, tilt up slightly, stand close to the frame edge and open the arms or step wide. Let the wide lens exaggerate the scene.",
        "coachingCue": "Phone low, arms open, step wide - let the 0.5x lens stretch it.",
        "cameraHint": "Use the ultra-wide end and keep feet a little inside the frame.",
        "avoid": "Centering a tiny subject; wide shots need a strong shape or gesture.",
        "keypoints": {
            "nose": kp(0.50, 0.12), "neck": kp(0.50, 0.19),
            "leftShoulder": kp(0.40, 0.26), "rightShoulder": kp(0.60, 0.26),
            "leftElbow": kp(0.25, 0.30), "leftWrist": kp(0.15, 0.24),
            "rightElbow": kp(0.75, 0.38), "rightWrist": kp(0.82, 0.50),
            "leftHip": kp(0.43, 0.50), "rightHip": kp(0.57, 0.50), "root": kp(0.50, 0.50),
            "leftKnee": kp(0.36, 0.70), "leftAnkle": kp(0.28, 0.92),
            "rightKnee": kp(0.64, 0.70), "rightAnkle": kp(0.72, 0.92),
        },
        "sourceIDs": ["stills_2026", "mavie_2026"],
    },
    {
        "id": "handsPockets", "name": "Hands in Pockets", "vibe": "Casual, low-effort, clean silhouette",
        "symbol": "figure.stand",
        "bestFor": ["PORTRAIT_FULL", "PORTRAIT_HALF", "GENERAL"],
        "styles": ["candid", "street", "fullBody", "filmDiary", "y2kFlash"],
        "instruction": "Thumbs or fingers loosely in pockets, elbows slightly out, body turned 30-45 degrees and weight on the back foot.",
        "coachingCue": "Thumbs in pockets, elbows soft, body turned 45 degrees.",
        "cameraHint": "A waist-level camera lengthens the legs in full-body frames.",
        "avoid": "Burying the whole hand or squaring up; the pockets should create shape, not hide the arms.",
        "keypoints": {
            "nose": kp(0.48, 0.11), "neck": kp(0.50, 0.18),
            "leftShoulder": kp(0.42, 0.24), "rightShoulder": kp(0.58, 0.24),
            "leftElbow": kp(0.34, 0.37), "leftWrist": kp(0.42, 0.49),
            "rightElbow": kp(0.66, 0.37), "rightWrist": kp(0.58, 0.49),
            "leftHip": kp(0.44, 0.51), "rightHip": kp(0.57, 0.51), "root": kp(0.50, 0.51),
            "leftKnee": kp(0.46, 0.72), "leftAnkle": kp(0.43, 0.93),
            "rightKnee": kp(0.55, 0.72), "rightAnkle": kp(0.58, 0.93),
        },
        "sourceIDs": ["hsm_pose", "mavie_2026"],
    },
    {
        "id": "midLaugh", "name": "Mid-Laugh", "vibe": "Warm, social, genuinely candid",
        "symbol": "face.smiling",
        "bestFor": ["GROUP_SHOT", "PORTRAIT_HALF", "GENERAL"],
        "styles": ["candid", "softMinimal", "filmDiary", "group", "goldenHour"],
        "instruction": "Prompt a real reaction - a joke, a memory, a whisper - and shoot between the laughs. Let one hand drift toward the hair or a friend.",
        "coachingCue": "Say something ridiculous and shoot between the real laughs.",
        "cameraHint": "Keep the shutter quick and shoot a short burst.",
        "avoid": "Saying 'laugh!' - it reads fake. Prompt a story or an inside joke instead.",
        "keypoints": {
            "nose": kp(0.53, 0.12), "neck": kp(0.50, 0.19),
            "leftShoulder": kp(0.42, 0.25), "rightShoulder": kp(0.58, 0.26),
            "leftElbow": kp(0.35, 0.38), "leftWrist": kp(0.44, 0.52),
            "rightElbow": kp(0.68, 0.30), "rightWrist": kp(0.56, 0.12),
            "leftHip": kp(0.44, 0.51), "rightHip": kp(0.58, 0.51), "root": kp(0.51, 0.51),
            "leftKnee": kp(0.47, 0.72), "leftAnkle": kp(0.46, 0.93),
            "rightKnee": kp(0.56, 0.72), "rightAnkle": kp(0.60, 0.92),
        },
        "sourceIDs": ["slr_pose", "mavie_2026"],
    },
    {
        "id": "cafeCandid", "name": "Café Candid", "vibe": "Soft lifestyle, unposed, intimate",
        "symbol": "cup.and.saucer.fill",
        "bestFor": ["PORTRAIT_HALF", "LOW_LIGHT_SCENE", "GENERAL"],
        "styles": ["filmDiary", "softMinimal", "candid", "cinematicHalfBody", "lowLight"],
        "instruction": "Seat the subject angled at a table, one forearm resting on it, and let them look out a window or toward a friend. Shoot from slightly across the table.",
        "coachingCue": "Rest an elbow on the table and look away from the lens.",
        "cameraHint": "Shoot across the table at eye level; let window light hit one side of the face.",
        "avoid": "Slouching back into the chair; sit toward the front edge to keep the spine long.",
        "keypoints": {
            "nose": kp(0.45, 0.14), "neck": kp(0.48, 0.21),
            "leftShoulder": kp(0.40, 0.27), "rightShoulder": kp(0.56, 0.27),
            "leftElbow": kp(0.33, 0.42), "leftWrist": kp(0.38, 0.56),
            "rightElbow": kp(0.68, 0.44), "rightWrist": kp(0.60, 0.34),
            "leftHip": kp(0.43, 0.55), "rightHip": kp(0.58, 0.55), "root": kp(0.50, 0.55),
            "leftKnee": kp(0.42, 0.74), "leftAnkle": kp(0.38, 0.92),
            "rightKnee": kp(0.62, 0.72), "rightAnkle": kp(0.58, 0.90),
        },
        "sourceIDs": ["mavie_2026", "hsm_pose", "slr_pose"],
    },
]

# ---------------------------------------------------------------------------
# Aesthetic ideas
# ---------------------------------------------------------------------------
IDEAS = [
    {
        "id": "golden_rim", "title": "Rim-Lit Golden Hour",
        "prompt": "Put the sun behind your subject, expose for their face, and let hair catch a warm rim. Keep highlights just below clipping.",
        "symbol": "sun.haze.fill", "category": "light",
        "bestFor": ["BACKLIT_SUBJECT", "PORTRAIT_HALF", "PORTRAIT_FULL"],
        "styles": ["goldenHour", "cinematicHalfBody"],
        "lighting": ["backlit"], "dayparts": ["goldenHour"],
        "sourceIDs": ["adobe_golden", "nikon_golden", "unsplash_lite"],
    },
    {
        "id": "golden_flare", "title": "Half-Hidden Sun Flare",
        "prompt": "Step until the sun peeks past a shoulder or leaf, then lower exposure a touch so the glow stays creamy instead of washing out skin.",
        "symbol": "sun.max.fill", "category": "light",
        "bestFor": ["BACKLIT_SUBJECT", "PORTRAIT_HALF"],
        "styles": ["goldenHour", "candid", "filmDiary"],
        "lighting": ["backlit", "balanced"], "dayparts": ["goldenHour"],
        "sourceIDs": ["adobe_golden", "nikon_golden"],
    },
    {
        "id": "window_soft", "title": "Window-Light Portrait",
        "prompt": "Seat your subject beside a large window, turn them 45 degrees into the light, and let the room fall a stop darker for soft shape.",
        "symbol": "square.split.2x1", "category": "light",
        "bestFor": ["PORTRAIT_CLOSEUP", "PORTRAIT_HALF"],
        "styles": ["softMinimal", "cleanHeadshot", "cinematicHalfBody"],
        "lighting": ["balanced", "harsh"], "dayparts": ["morning", "midday", "goldenHour"],
        "sourceIDs": ["hsm_pose", "slr_pose", "unsplash_lite"],
    },
    {
        "id": "open_shade", "title": "Open Shade, Bright Backdrop",
        "prompt": "When the sun is harsh, move into open shade and keep a bright wall or street behind your subject for clean, even skin.",
        "symbol": "cloud.sun.fill", "category": "light",
        "bestFor": ["PORTRAIT_HALF", "PORTRAIT_FULL", "BACKLIT_SUBJECT"],
        "styles": ["softMinimal", "candid", "goldenHour"],
        "lighting": ["harsh", "balanced"], "dayparts": ["midday", "goldenHour"],
        "sourceIDs": ["adobe_golden", "fivek", "unsplash_lite"],
    },
    {
        "id": "direct_flash", "title": "Direct Flash Night",
        "prompt": "Shoot close with direct flash after dark: bright subject, dark background, hard shadow, zero apologies.",
        "symbol": "bolt.fill", "category": "flash",
        "bestFor": ["LOW_LIGHT_SCENE", "PORTRAIT_HALF", "GROUP_SHOT"],
        "styles": ["y2kFlash", "filmDiary"],
        "lighting": ["lowLight"], "dayparts": ["night"],
        "sourceIDs": ["stills_2026", "mavie_2026"],
    },
    {
        "id": "digicam_close", "title": "Digicam Close-Up",
        "prompt": "Step closer than feels polite, keep some grain, and let the background fall into imperfect night color.",
        "symbol": "camera.fill", "category": "flash",
        "bestFor": ["LOW_LIGHT_SCENE", "PORTRAIT_CLOSEUP", "GROUP_SHOT"],
        "styles": ["y2kFlash", "filmDiary", "candid"],
        "lighting": ["lowLight", "balanced"], "dayparts": ["night", "goldenHour"],
        "sourceIDs": ["mavie_2026", "stills_2026"],
    },
    {
        "id": "movie_still", "title": "Movie-Still Contrast",
        "prompt": "Look for cool shade or blue hour behind your subject and warm skin in front. Slightly lower exposure and add a gentle vignette.",
        "symbol": "clapperboard.fill", "category": "color",
        "bestFor": ["BACKLIT_SUBJECT", "PORTRAIT_HALF", "LOW_LIGHT_SCENE"],
        "styles": ["moodyCinema", "cinematicHalfBody"],
        "lighting": ["lowLight", "backlit", "balanced"], "dayparts": ["goldenHour", "night"],
        "sourceIDs": ["stills_2026", "fivek", "unsplash_lite"],
    },
    {
        "id": "photo_dump", "title": "Photo-Dump Frame",
        "prompt": "Don't chase one perfect shot: grab a wide, a mid and a detail in the same spot. One slightly imperfect frame makes the set feel real.",
        "symbol": "square.grid.2x2.fill", "category": "story",
        "bestFor": ["ANY"],
        "styles": ["filmDiary", "candid", "y2kFlash"],
        "lighting": ["ANY"], "dayparts": ["ANY"],
        "sourceIDs": ["mavie_2026", "stills_2026"],
    },
    {
        "id": "foreground_frame", "title": "Foreground Frame",
        "prompt": "Shoot through leaves, a doorway or cafe glass so the foreground frames the face and adds depth.",
        "symbol": "viewfinder", "category": "composition",
        "bestFor": ["PORTRAIT_HALF", "BACKLIT_SUBJECT", "GENERAL"],
        "styles": ["filmDiary", "candid", "cinematicHalfBody"],
        "lighting": ["balanced", "backlit"], "dayparts": ["ANY"],
        "sourceIDs": ["stills_2026", "ava", "unsplash_lite"],
    },
    {
        "id": "leading_lines", "title": "Leading Lines",
        "prompt": "Find a rail, curb, wall or row of lights and let it run from the frame edge toward your subject.",
        "symbol": "arrow.up.right", "category": "composition",
        "bestFor": ["PORTRAIT_FULL", "GENERAL", "GROUP_SHOT"],
        "styles": ["street", "fullBody", "ruleOfThirds", "moodyCinema"],
        "lighting": ["ANY"], "dayparts": ["ANY"],
        "sourceIDs": ["ava", "hsm_pose", "unsplash_lite"],
    },
    {
        "id": "negative_space", "title": "Negative Space Pop",
        "prompt": "Make your subject small against a clean sky, wall or bright blank field. Real minimal photos skew bright and low-saturation, so protect the empty space.",
        "symbol": "square.dashed", "category": "composition",
        "bestFor": ["PORTRAIT_FULL", "PORTRAIT_HALF", "BACKLIT_SUBJECT"],
        "styles": ["softMinimal", "ruleOfThirds", "street"],
        "lighting": ["balanced", "overexposed"], "dayparts": ["midday", "morning"],
        "sourceIDs": ["unsplash_lite", "ava"],
    },
    {
        "id": "blue_hour", "title": "Blue-Hour Glow",
        "prompt": "Wait 10-20 minutes after sunset. Balance cool sky against warm windows or streetlights, and brace the phone or use a wall for a steadier slow shutter.",
        "symbol": "moon.stars.fill", "category": "light",
        "bestFor": ["LOW_LIGHT_SCENE", "BACKLIT_SUBJECT", "GENERAL"],
        "styles": ["moodyCinema", "goldenHour", "cinematicHalfBody"],
        "lighting": ["lowLight", "backlit"], "dayparts": ["night", "goldenHour"],
        "sourceIDs": ["adobe_golden", "unsplash_lite", "fivek"],
    },
    {
        "id": "low_angle_street", "title": "Low-Angle Streetwear",
        "prompt": "Drop the phone near waist height, tilt up slightly, and have your subject take a slow step toward the lens. Let the wide lens stretch the scene.",
        "symbol": "arrow.up.left.and.arrow.down.right", "category": "angle",
        "bestFor": ["PORTRAIT_FULL", "GENERAL"],
        "styles": ["street", "y2kFlash", "fullBody", "candid"],
        "lighting": ["balanced", "backlit"], "dayparts": ["midday", "goldenHour"],
        "sourceIDs": ["stills_2026", "mavie_2026", "hsm_pose"],
    },
    {
        "id": "motion_blur", "title": "One Blurry Frame",
        "prompt": "Slow the shutter a little, ask for a turn or a dance step, and keep one frame with real motion. Brace your elbows or pan with the subject.",
        "symbol": "wind", "category": "motion",
        "bestFor": ["GENERAL", "LOW_LIGHT_SCENE", "PORTRAIT_HALF"],
        "styles": ["filmDiary", "y2kFlash", "candid"],
        "lighting": ["lowLight", "balanced"], "dayparts": ["night", "goldenHour"],
        "sourceIDs": ["mavie_2026", "stills_2026"],
    },
    {
        "id": "mirror_selfie", "title": "Casual Mirror Selfie",
        "prompt": "Use direct flash in a mirror, let the phone cover part of the face, and keep the outfit and room details in frame.",
        "symbol": "person.crop.square", "category": "flash",
        "bestFor": ["LOW_LIGHT_SCENE", "GROUP_SHOT"],
        "styles": ["y2kFlash", "candid"],
        "lighting": ["lowLight", "balanced"], "dayparts": ["night"],
        "sourceIDs": ["mavie_2026"],
    },
    {
        "id": "sensory_detail", "title": "Sensory Detail",
        "prompt": "Skip the face for one frame: shoot hands, jewelry, fabric, coffee or shoes in soft side light. Texture carries the mood.",
        "symbol": "sparkles", "category": "texture",
        "bestFor": ["ANY"],
        "styles": ["filmDiary", "softMinimal", "cinematicHalfBody"],
        "lighting": ["balanced", "backlit"], "dayparts": ["ANY"],
        "sourceIDs": ["stills_2026", "mavie_2026", "unsplash_lite"],
    },
]

KB = {
    "version": "1.0.0",
    "title": "FrameMind Photographer Knowledge Base",
    "compiled": date.today().isoformat(),
    "notes": (
        "The JSON layer is an inspectable knowledge base compiled from real photographer education and aggregate "
        "statistics of open photo datasets (Unsplash Lite 1.4.0, MIT-Adobe FiveK, AVA). The Unsplash aggregates "
        "were computed for FrameMind: 25,000-photo EXIF/aspect query plus a 456-photo tone sample. No source "
        "images or dataset files are redistributed. FrameMind also bundles PoseContextRanker.mlmodel, a small "
        "Core ML neural network trained from COCO 2017 person_keypoints + caption annotations; its model card is "
        "in trainedModel and Training/MODEL_CARD.md. All inference runs on-device through Core ML."
    ),
    "sources": SOURCES,
    "datasetEvidence": DATASET_EVIDENCE,
    "intentStyleWeights": INTENT_STYLE_WEIGHTS,
    "stylePriors": STYLE_PRIORS,
    "looks": LOOKS,
    "poses": POSES,
    "aestheticIdeas": IDEAS,
}


def main() -> None:
    # Attach context/angle/outfit/environment metadata to the original poses and
    # merge the extended pose library (formal, street, seated, dynamic, cosplay).
    for pose in POSES:
        meta = POSE_META.get(pose["id"], {})
        pose["family"] = pose.get("family", meta.get("family", "standing"))
        pose["angleClass"] = pose.get("angleClass", meta.get("angleClass", "eyeLevel"))
        pose["motion"] = pose.get("motion", meta.get("motion"))
        pose["outfits"] = pose.get("outfits", meta.get("outfits", ["casual"]))
        pose["environments"] = pose.get("environments", meta.get("environments", ["any"]))
        if pose["id"] in KEYFRAME_OVERRIDES:
            pose["keyframes"] = KEYFRAME_OVERRIDES[pose["id"]]
        pose.setdefault("keyframes", None)
    for extra in EXTRA_POSES:
        extra.setdefault("keyframes", None)
        POSES.append(extra)

    # --- integrity checks before writing ---
    source_ids = {s["id"] for s in SOURCES}
    style_ids = set(next(iter(INTENT_STYLE_WEIGHTS.values())).keys())
    intent_ids = set(INTENT_STYLE_WEIGHTS.keys())
    assert len(style_ids) == 13, style_ids
    assert len(intent_ids) == 7, intent_ids
    for intent, weights in INTENT_STYLE_WEIGHTS.items():
        missing = style_ids - set(weights.keys())
        assert not missing, f"{intent} missing {missing}"
        vals = sorted(weights.values(), reverse=True)
        assert vals[0] <= 1.0 and vals[-1] >= 0
    for prior in STYLE_PRIORS:
        assert prior["style"] in style_ids, prior["style"]
        assert set(prior["lightingEV"].keys()) == {"balanced", "lowLight", "backlit", "harsh", "overexposed", "underexposed"}
        assert len(prior["zoomRange"]) == 2 and prior["zoomRange"][0] < prior["zoomRange"][1]
        assert any(l["id"] == prior["lookID"] for l in LOOKS), prior["lookID"]
        assert set(prior["poseIDs"]) <= {p["id"] for p in POSES}, prior["poseIDs"]
        assert set(prior["sourceIDs"]) <= source_ids, prior["sourceIDs"]
    assert {p["style"] for p in STYLE_PRIORS} == style_ids, "every style needs a prior"
    assert len(LOOKS) == 13
    for look in LOOKS:
        assert set(look["sourceIDs"]) <= source_ids, (look["id"], set(look["sourceIDs"]) - source_ids)
        r = look["recipe"]
        assert 0 <= r["grain"] <= 1 and 0 <= r["vignette"] <= 1 and 0 <= r["fade"] <= 1
        assert 0 <= r["bloom"] <= 1 and -0.6 <= r["exposureEV"] <= 0.6
    valid_bones = {
        "nose", "neck", "leftEye", "rightEye", "leftEar", "rightEar", "leftShoulder", "rightShoulder",
        "leftElbow", "rightElbow", "leftWrist", "rightWrist", "leftHip", "rightHip", "leftKnee",
        "rightKnee", "leftAnkle", "rightAnkle", "root",
    }
    valid_outfits = {"any", "casual", "formal", "street", "cosplay", "athletic", "outerwear"}
    valid_environments = {"any", "nature", "urban", "beach", "cafe", "indoor", "night", "stage", "plain", "unknown"}
    valid_angles = {"eyeLevel", "lowAngle", "highAngle", "overhead", "dutchTilt", "wideAngle"}
    valid_motions = {None, "walk", "hairFlip", "spin", "jump", "run", "dance", "sweep", "land", "cast"}
    pose_ids = [p["id"] for p in POSES]
    assert len(pose_ids) == len(set(pose_ids)), "duplicate pose ids"
    for pose in POSES:
        assert set(pose["sourceIDs"]) <= source_ids, pose["id"]
        assert set(pose["keypoints"].keys()) <= valid_bones, pose["id"]
        for name, pt in pose["keypoints"].items():
            assert 0 <= pt["x"] <= 1 and 0 <= pt["y"] <= 1, (pose["id"], name)
        assert pose["angleClass"] in valid_angles, pose["id"]
        assert set(pose["outfits"]) <= valid_outfits, pose["id"]
        assert set(pose["environments"]) <= valid_environments, pose["id"]
        assert pose["motion"] in valid_motions, pose["id"]
        if pose.get("keyframes"):
            assert len(pose["keyframes"]) >= 2, pose["id"]
            for frame in pose["keyframes"]:
                assert set(frame.keys()) <= valid_bones, pose["id"]
                for name, pt in frame.items():
                    assert 0 <= pt["x"] <= 1 and 0 <= pt["y"] <= 1, (pose["id"], "keyframe", name)
            assert pose["motion"] is not None, pose["id"]
        assert pose["family"] in {"standing", "closeup", "motion", "lean", "wideAngle", "candid", "seated", "formal", "street", "cosplay", "crouch", "angle", "mirror"}, pose["id"]
    for idea in IDEAS:
        assert set(idea["sourceIDs"]) <= source_ids, idea["id"]
        assert idea["bestFor"] == ["ANY"] or set(idea["bestFor"]) <= intent_ids, idea["id"]
        assert set(idea["styles"]) <= style_ids, idea["id"]
        assert set(idea["lighting"]) <= {"ANY", "balanced", "lowLight", "backlit", "harsh", "overexposed", "underexposed"}, idea["id"]
        assert set(idea["dayparts"]) <= {"ANY", "morning", "midday", "goldenHour", "night"}, idea["id"]
    for ev in DATASET_EVIDENCE:
        assert ev["sourceID"] in source_ids, ev["id"]

    if METRICS_PATH.exists():
        metrics = json.loads(METRICS_PATH.read_text(encoding="utf-8"))
        train_samples = int(metrics.get("train", {}).get("samples", 0))
        val_samples = int(metrics.get("val", {}).get("samples", 0))
        val_auc = float(metrics.get("best_val_auc", 0.0))
        val_acc = float(metrics.get("val_accuracy_at_best_auc", 0.0))
        aug = metrics.get("augmentation")
        augment_note = f" ({aug})" if aug else ""
        evidence_summary = (
            f"Trained the FrameMind PoseContextRanker MLP on {train_samples:,} COCO person samples{augment_note} "
            f"and evaluated on {val_samples:,} held-out person images: validation "
            f"ROC-AUC {val_auc:.4f}, accuracy {val_acc:.4f}. Inputs combine a 24-d scene context "
            "vector (environment, people bucket, framing, open side, orientation) with 13 torso-normalized "
            "COCO joints. Annotations only; captions were reduced to environment buckets."
        )
        coco_evidence = {
            "id": "coco_pose_ranker",
            "sourceID": "coco_2017",
            "summary": evidence_summary,
            "metrics": {
                "trainSamples": train_samples,
                "valSamples": val_samples,
                "valAUC": val_auc,
                "valAccuracy": val_acc,
                "bestEpoch": float(metrics.get("best_epoch", 0)),
                "trainingSeconds": float(metrics.get("training_seconds", 0)),
            },
        }
        if not any(ev["id"] == "coco_pose_ranker" for ev in DATASET_EVIDENCE):
            DATASET_EVIDENCE.append(coco_evidence)
        KB["trainedModel"] = {
            "id": "PoseContextRanker",
            "version": "1.0.0",
            "task": "Predicts how well a pose shape fits a scene (environment, people count, framing, open side, orientation); sigmoid compatibility score.",
            "architecture": "MLP 63 -> 96 -> 48 -> 1 (ReLU, ReLU, sigmoid)",
            "input": "24-d context vector + 13 torso-normalized COCO joints (39-d)",
            "output": "Compatibility score in 0...1",
            "dataset": "COCO 2017 person_keypoints + captions annotations (images not downloaded)",
            "license": "Annotations CC BY 4.0; model weights MIT",
            "modelFile": "PoseContextRanker.mlmodel",
            "trainedAt": metrics.get("trained_at", ""),
            "inputDim": 63,
            "contextDim": 24,
            "poseDim": 39,
            "trainSamples": train_samples,
            "valSamples": val_samples,
            "valAUC": val_auc,
            "valAccuracy": val_acc,
        }
    else:
        KB.pop("trainedModel", None)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(KB, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Wrote {OUT} ({OUT.stat().st_size} bytes)")
    print("Sources:", len(SOURCES), "| Looks:", len(LOOKS), "| Poses:", len(POSES), "| Ideas:", len(IDEAS))
    for intent in ["PORTRAIT_CLOSEUP", "PORTRAIT_HALF", "PORTRAIT_FULL", "GROUP_SHOT", "LOW_LIGHT_SCENE", "BACKLIT_SUBJECT", "GENERAL"]:
        items = sorted(INTENT_STYLE_WEIGHTS[intent].items(), key=lambda kv: -kv[1])
        print(f"{intent}: " + ", ".join(f"{k}({v:.2f})" for k, v in items[:5]))


if __name__ == "__main__":
    main()
