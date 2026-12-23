#!/usr/bin/env python3
"""Feature extraction shared by FrameMind's pose-ranker training and export.

Model inputs (one float32 vector, length 63):

  context[24]
    0..8   one-hot environment kind:
           nature, urban, beach, cafe, indoor, night, stage, plain, unknown
    9..11  people bucket: solo (1), duo (2), group (3+)
    12..14 framing bucket: closeup (coverage >= 0.72), half (>= 0.40), full/wide
    15..17 open side: left, right, center (based on subject center x)
    18..20 orientation: portrait (< 0.9), square (0.9..1.1), landscape (> 1.1)
    21     coverage (0..1)
    22     people count normalized: min(count, 6) / 6
    23     horizontal offset from center: abs(cx - 0.5) * 2

  pose[39]
    13 joints in JOINT_ORDER, each (x, y, visible):
      torso-normalized pixel coordinates (origin at the midpoint between
      shoulder midpoint and hip midpoint, divided by the shoulder-to-hip
      distance), clamped to [-4, 4]. Missing joints are (0, 0, 0).

The exact same math is implemented in Swift in PoseFeatureBuilder.swift.
"""
from __future__ import annotations

import json
import math
from pathlib import Path
from typing import Iterable

ENV_KINDS = ["nature", "urban", "beach", "cafe", "indoor", "night", "stage", "plain", "unknown"]
JOINT_ORDER = [
    "nose",
    "leftShoulder", "rightShoulder",
    "leftElbow", "rightElbow",
    "leftWrist", "rightWrist",
    "leftHip", "rightHip",
    "leftKnee", "rightKnee",
    "leftAnkle", "rightAnkle",
]
GUIDE_W = 900.0
GUIDE_H = 1200.0
CONTEXT_DIM = 24
POSE_DIM = len(JOINT_ORDER) * 3
FEATURE_DIM = CONTEXT_DIM + POSE_DIM  # 63

# Keyword groups used to bucket COCO captions into the same 9 environment kinds
# that the iOS app derives from Apple Vision's ClassifyImageRequest labels.
ENV_KEYWORDS: dict[str, list[str]] = {
    "stage": ["stage", "concert", "wedding", "party", "festival", "costume", "cosplay", "performance", "theater", "theatre", "dance", "dancing", "parade", "catwalk", "runway"],
    "cafe": ["cafe", "café", "coffee", "restaurant", "bakery", "kitchen", "dining", "pizza", "wine", "pub", "bistro", "food", "meal", "cake", "breakfast", "lunch", "dinner", "menu", "espresso", "donut", "sandwich", "bar "],
    "beach": ["beach", "ocean", "sea ", "seashore", "shore", "surf", "surfboard", "coast", "lake", "river", "water", "harbor", "pier", "island", "bay", "waterfall", "pool", "wave"],
    "night": ["night", "midnight", "neon", "dark", "evening", "dusk", "stars", "moonlight", "candlelight"],
    "urban": ["street", "city", "downtown", "urban", "alley", "building", "skyscraper", "bridge", "crosswalk", "sidewalk", "traffic", "subway", "storefront", "market", "rooftop", "parking", "skyline", "road"],
    "nature": ["forest", "mountain", "park", "tree", "garden", "field", "flower", "grass", "meadow", "valley", "woods", "woodland", "countryside", "desert", "snow", "glacier", "cliff", "hill", "plant"],
    "indoor": ["room", "bedroom", "living room", "office", "library", "museum", "hotel", "bathroom", "apartment", "house", "couch", "sofa", "bed", "indoor", "inside", "hallway"],
    "plain": ["studio", "white background", "plain", "backdrop", "wall", "minimal", "solid color"],
}
ENV_PRIORITY = ["stage", "cafe", "beach", "night", "urban", "nature", "indoor", "plain"]
cap_patterns_compiled: dict[str, list[str]] = ENV_KEYWORDS


def _clamp(v: float, lo: float, hi: float) -> float:
    return max(lo, min(hi, v))


def environment_from_text(text: str) -> str:
    lowered = " " + text.lower() + " "
    for kind in ENV_PRIORITY:
        for kw in ENV_KEYWORDS[kind]:
            if kw in lowered:
                return kind
    return "unknown"


def context_vector(
    environment: str,
    people_count: int,
    coverage: float,
    center_x: float,
    width: float,
    height: float,
) -> list[float]:
    vector = [0.0] * CONTEXT_DIM
    env = environment if environment in ENV_KINDS else "unknown"
    vector[ENV_KINDS.index(env)] = 1.0

    people_bucket = 0 if people_count <= 1 else (1 if people_count == 2 else 2)
    vector[9 + people_bucket] = 1.0

    cov = _clamp(float(coverage), 0.0, 1.0)
    frame_bucket = 0 if cov >= 0.72 else (1 if cov >= 0.40 else 2)
    vector[12 + frame_bucket] = 1.0

    cx = _clamp(float(center_x), 0.0, 1.0)
    if cx < 0.42:
        open_side = 1  # subject on the left -> open space on the right
    elif cx > 0.58:
        open_side = 0
    else:
        open_side = 2
    vector[15 + open_side] = 1.0

    aspect = float(width) / max(float(height), 1e-6)
    orientation = 0 if aspect < 0.9 else (1 if aspect <= 1.1 else 2)
    vector[18 + orientation] = 1.0

    vector[21] = cov
    vector[22] = min(max(float(people_count), 0.0), 6.0) / 6.0
    vector[23] = _clamp(abs(cx - 0.5) * 2.0, 0.0, 1.0)
    return vector


def _mean(points: list[tuple[float, float]]) -> tuple[float, float] | None:
    if not points:
        return None
    return (sum(p[0] for p in points) / len(points), sum(p[1] for p in points) / len(points))


def normalize_pose_points(
    pixel_points: dict[str, tuple[float, float]],
    frame_w: float,
    frame_h: float,
) -> list[float]:
    """Torso-normalizes available joints and returns 13 * (x, y, visible)."""
    shoulder_pts = [pixel_points[j] for j in ("leftShoulder", "rightShoulder") if j in pixel_points]
    hip_pts = [pixel_points[j] for j in ("leftHip", "rightHip") if j in pixel_points]
    shoulder_mid = _mean(shoulder_pts)
    hip_mid = _mean(hip_pts)

    min_scale = 0.08 * frame_h
    if shoulder_mid is not None and hip_mid is not None:
        center = ((shoulder_mid[0] + hip_mid[0]) / 2.0, (shoulder_mid[1] + hip_mid[1]) / 2.0)
        scale = max(math.hypot(shoulder_mid[0] - hip_mid[0], shoulder_mid[1] - hip_mid[1]), min_scale)
    elif shoulder_mid is not None or hip_mid is not None:
        center = shoulder_mid if shoulder_mid is not None else hip_mid  # type: ignore[assignment]
        scale = 0.30 * frame_h
    else:
        center = (frame_w / 2.0, frame_h / 2.0)
        scale = 0.30 * frame_h

    vector: list[float] = []
    for joint in JOINT_ORDER:
        point = pixel_points.get(joint)
        if point is None:
            vector.extend([0.0, 0.0, 0.0])
            continue
        x = _clamp((point[0] - center[0]) / scale, -4.0, 4.0)
        y = _clamp((point[1] - center[1]) / scale, -4.0, 4.0)
        vector.extend([round(x, 6), round(y, 6), 1.0])
    return vector


def pose_vector_from_keypoints(keypoints: dict[str, dict], frame_w: float = GUIDE_W, frame_h: float = GUIDE_H) -> list[float]:
    pixel = {
        joint: (float(point["x"]) * frame_w, float(point["y"]) * frame_h)
        for joint, point in keypoints.items()
        if joint in JOINT_ORDER
    }
    return normalize_pose_points(pixel, frame_w, frame_h)


COCO_NAME_MAP = {
    "left_shoulder": "leftShoulder",
    "right_shoulder": "rightShoulder",
    "left_elbow": "leftElbow",
    "right_elbow": "rightElbow",
    "left_wrist": "leftWrist",
    "right_wrist": "rightWrist",
    "left_hip": "leftHip",
    "right_hip": "rightHip",
    "left_knee": "leftKnee",
    "right_knee": "rightKnee",
    "left_ankle": "leftAnkle",
    "right_ankle": "rightAnkle",
}


def flip_environment_context(context: list[float]) -> list[float]:
    """Mirrors a 24-d context vector horizontally (left/right open-side swap)."""
    flipped = list(context)
    flipped[15], flipped[16] = context[16], context[15]
    return flipped


# Mirror map for the 13 joints in JOINT_ORDER (nose, L/R shoulder, L/R elbow,
# L/R wrist, L/R hip, L/R knee, L/R ankle).
FLIP_JOINT_INDEX = {0: 0, 1: 2, 2: 1, 3: 4, 4: 3, 5: 6, 6: 5, 7: 8, 8: 7, 9: 10, 10: 9, 11: 12, 12: 11}


def flip_pose_vector(pose: list[float]) -> list[float]:
    """Mirrors a torso-normalized pose vector horizontally (swaps L/R joints)."""
    flipped = [0.0] * len(pose)
    for joint_index in range(len(JOINT_ORDER)):
        mirrored = FLIP_JOINT_INDEX[joint_index]
        src = joint_index * 3
        dst = mirrored * 3
        visible = pose[src + 2]
        if visible > 0.5:
            flipped[dst] = -pose[src]
            flipped[dst + 1] = pose[src + 1]
            flipped[dst + 2] = visible
    return flipped


def pose_vector_from_coco(keypoints_flat: list[float], names: list[str], width: float, height: float) -> list[float]:
    pixel: dict[str, tuple[float, float]] = {}
    for idx, raw_name in enumerate(names):
        name = COCO_NAME_MAP.get(raw_name, raw_name)
        if name not in JOINT_ORDER:
            continue
        v = keypoints_flat[idx * 3 + 2]
        if v <= 0:
            continue
        x = keypoints_flat[idx * 3]
        y = keypoints_flat[idx * 3 + 1]
        if x <= 0 or y <= 0 or x > width or y > height:
            continue
        pixel[name] = (float(x), float(y))
    return normalize_pose_points(pixel, float(width), float(height))


def load_knowledge_base(path: str | Path) -> dict:
    return json.loads(Path(path).read_text(encoding="utf-8"))


if __name__ == "__main__":
    kb = load_knowledge_base(Path(__file__).resolve().parents[1] / "FrameMind" / "Resources" / "Knowledge" / "photographer_knowledge.json")
    pose = next(p for p in kb["poses"] if p["id"] == "triangle")
    ctx = context_vector("urban", 1, 0.55, 0.55, 900, 1200)
    pv = pose_vector_from_keypoints(pose["keypoints"])
    print("dims", len(ctx), len(pv), "total", len(ctx) + len(pv), "poses", len(kb["poses"]))
    print("sample pose vector:", [round(x, 3) for x in pv[:9]])
