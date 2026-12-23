#!/usr/bin/env python3
"""Trains FrameMind's Context → Pose compatibility MLP on COCO 2017 annotations.

Data (annotations only; no images are needed or downloaded):
  * person_keypoints_{train,val}2017.json  — 17 keypoints + bounding boxes
  * captions_{train,val}2017.json          — environment keywords

Task: given a scene context vector (24 dims) and a candidate pose vector (39 dims),
predict whether this pose fits this environment. Positive pairs are the primary
person's real pose in a real photo. Negative pairs pair the same context with a
random (or same-environment) pose from another photo. Because every pose vector
appears as both a positive and a negative, the network must learn context × pose
interactions rather than a pose-only prior.

Outputs (Training/artifacts/):
  pose_ranker.pt       PyTorch state dict (best validation AUC)
  metrics.json         validation metrics + dataset/split counts
  model_meta.json      architecture + feature specification
  golden_features.json one context+pose vector and its expected score (Swift parity test)

Usage:
  python Training/train_pose_ranker.py --annotations /path/to/annotations --epochs 14
"""
from __future__ import annotations

import argparse
import json
import math
import random
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
from sklearn.metrics import accuracy_score, roc_auc_score

from features import (
    CONTEXT_DIM,
    ENV_KINDS,
    FEATURE_DIM,
    JOINT_ORDER,
    POSE_DIM,
    context_vector,
    environment_from_text,
    flip_environment_context,
    flip_pose_vector,
    load_knowledge_base,
    pose_vector_from_coco,
    pose_vector_from_keypoints,
)

ROOT = Path(__file__).resolve().parents[1]
KNOWLEDGE_PATH = ROOT / "FrameMind" / "Resources" / "Knowledge" / "photographer_knowledge.json"


class PoseRankerMLP(nn.Module):
    def __init__(self, input_dim: int = FEATURE_DIM, hidden1: int = 96, hidden2: int = 48, dropout: float = 0.10):
        super().__init__()
        self.fc1 = nn.Linear(input_dim, hidden1)
        self.fc2 = nn.Linear(hidden1, hidden2)
        self.fc3 = nn.Linear(hidden2, 1)
        self.dropout = nn.Dropout(dropout)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        x = torch.relu(self.fc1(x))
        x = self.dropout(x)
        x = torch.relu(self.fc2(x))
        x = self.dropout(x)
        return self.fc3(x).squeeze(-1)


def build_samples(kp_path: Path, cap_path: Path) -> tuple[list[dict], dict]:
    """Loads COCO annotations and returns one context+pose sample per valid image."""
    started = time.time()
    with open(cap_path, "r", encoding="utf-8") as f:
        captions = json.load(f)
    captions_by_image: dict[int, list[str]] = defaultdict(list)
    for annotation in captions["annotations"]:
        captions_by_image[int(annotation["image_id"])].append(annotation["caption"])
    caption_count = len(captions["annotations"])
    del captions

    with open(kp_path, "r", encoding="utf-8") as f:
        keypoints = json.load(f)

    person_category = next(c for c in keypoints["categories"] if c["name"] == "person") if any(
        c["name"] == "person" for c in keypoints["categories"]
    ) else keypoints["categories"][0]
    names = person_category["keypoints"]
    person_id = person_category["id"]
    images = {int(image["id"]): image for image in keypoints["images"]}

    annotations_by_image: dict[int, list[dict]] = defaultdict(list)
    for annotation in keypoints["annotations"]:
        if annotation.get("iscrowd"):
            continue
        if annotation.get("category_id") != person_id:
            continue
        if annotation.get("num_keypoints", 0) < 5:
            continue
        annotations_by_image[int(annotation["image_id"])].append(annotation)

    samples: list[dict] = []
    for image_id, annotations in annotations_by_image.items():
        image = images.get(image_id)
        caption_text = " ".join(captions_by_image.get(image_id, []))
        if image is None or not caption_text:
            continue
        width, height = float(image["width"]), float(image["height"])
        image_area = width * height

        significant = [
            a for a in annotations
            if (a["bbox"][2] * a["bbox"][3]) > 0.004 * image_area and a["bbox"][3] > 0.08 * height
        ]
        if not significant:
            significant = annotations
        primary = max(significant, key=lambda a: a["bbox"][2] * a["bbox"][3])
        bbox = primary["bbox"]
        coverage = max(0.0, min(1.0, float(bbox[3]) / height))
        center_x = max(0.0, min(1.0, (float(bbox[0]) + float(bbox[2]) / 2.0) / width))
        people = max(1, len(annotations))

        environment = environment_from_text(caption_text)
        context = context_vector(environment, people, coverage, center_x, width, height)
        pose = pose_vector_from_coco(primary["keypoints"], names, width, height)
        if sum(1 for v in pose[2::3] if v > 0.5) < 4:
            continue
        samples.append({
            "image_id": image_id,
            "env": environment,
            "people": people,
            "coverage": coverage,
            "context": np.asarray(context, dtype=np.float32),
            "pose": np.asarray(pose, dtype=np.float32),
        })

    meta = {
        "caption_annotations": caption_count,
        "keypoint_annotations": len(keypoints["annotations"]),
        "images_with_person": len(annotations_by_image),
        "samples": len(samples),
        "load_seconds": round(time.time() - started, 1),
    }
    return samples, meta


def sample_negative_indices(samples: list[dict], rng: random.Random, hard_probability: float = 0.5) -> list[int]:
    by_env: dict[str, list[int]] = defaultdict(list)
    for index, sample in enumerate(samples):
        by_env[sample["env"]].append(index)
    total = len(samples)
    negatives: list[int] = []
    for index, sample in enumerate(samples):
        candidates = [i for i in by_env[sample["env"]] if i != index]
        if candidates and rng.random() < hard_probability:
            negatives.append(rng.choice(candidates))
        else:
            choice = rng.randrange(total - 1)
            if choice >= index:
                choice += 1
            negatives.append(choice)
    return negatives


def build_pair_dataset(
    samples: list[dict],
    negatives: list[int],
) -> tuple[np.ndarray, np.ndarray]:
    contexts = np.stack([s["context"] for s in samples])
    poses = np.stack([s["pose"] for s in samples])
    neg_poses = np.stack([samples[j]["pose"] for j in negatives])
    positives = np.concatenate([contexts, poses], axis=1)
    negatives_arr = np.concatenate([contexts, neg_poses], axis=1)
    features = np.concatenate([positives, negatives_arr], axis=0).astype(np.float32)
    labels = np.concatenate([np.ones(len(samples), dtype=np.float32), np.zeros(len(samples), dtype=np.float32)])
    return features, labels


def fixed_val_negatives(samples: list[dict]) -> list[int]:
    by_env: dict[str, list[int]] = defaultdict(list)
    for index, sample in enumerate(samples):
        by_env[sample["env"]].append(index)
    negatives = []
    for index, sample in enumerate(samples):
        candidates = [i for i in by_env[sample["env"]] if i != index]
        if candidates:
            negatives.append(candidates[0])
        else:
            negatives.append((index + 1) % len(samples))
    return negatives


@torch.no_grad()
def predict_scores(model: nn.Module, features: np.ndarray, batch_size: int = 2048) -> np.ndarray:
    model.eval()
    outputs = []
    for start in range(0, len(features), batch_size):
        batch = torch.from_numpy(features[start:start + batch_size])
        logits = model(batch)
        outputs.append(torch.sigmoid(logits).cpu().numpy())
    return np.concatenate(outputs, axis=0)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--annotations", type=Path, required=True, help="Folder with COCO 2017 annotation JSON files")
    parser.add_argument("--out", type=Path, default=ROOT / "Training" / "artifacts")
    parser.add_argument("--epochs", type=int, default=14)
    parser.add_argument("--batch-size", type=int, default=512)
    parser.add_argument("--lr", type=float, default=1.5e-3)
    parser.add_argument("--weight-decay", type=float, default=1e-4)
    parser.add_argument("--max-train-samples", type=int, default=90000)
    parser.add_argument("--max-val-samples", type=int, default=20000)
    parser.add_argument("--augment", action=argparse.BooleanOptionalAction, default=True, help="Horizontal-flip augmentation (default on)")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    random.seed(args.seed)
    np.random.seed(args.seed)
    torch.manual_seed(args.seed)
    args.out.mkdir(parents=True, exist_ok=True)

    print("[1/4] Loading COCO keypoint + caption annotations...")
    train_samples, train_meta = build_samples(
        args.annotations / "person_keypoints_train2017.json",
        args.annotations / "captions_train2017.json",
    )
    val_samples, val_meta = build_samples(
        args.annotations / "person_keypoints_val2017.json",
        args.annotations / "captions_val2017.json",
    )
    rng = random.Random(args.seed)
    source_train_count = len(train_samples)
    if args.augment:
        # Horizontal flip is a valid symmetry for the 13-joint pose + context spec:
        # mirror the pose (swap L/R joints, negate x) and swap left/right open side.
        augmented: list[dict] = []
        for sample in train_samples:
            augmented.append(sample)
            flipped_context = flip_environment_context(sample["context"].tolist())
            flipped_pose = flip_pose_vector(sample["pose"].tolist())
            augmented.append({
                **sample,
                "context": np.asarray(flipped_context, dtype=np.float32),
                "pose": np.asarray(flipped_pose, dtype=np.float32),
                "augmented": True,
            })
        train_samples = augmented
        rng.shuffle(train_samples)
    if len(train_samples) > args.max_train_samples:
        train_samples = rng.sample(train_samples, args.max_train_samples)
    if len(val_samples) > args.max_val_samples:
        val_samples = rng.sample(val_samples, args.max_val_samples)
    print(f"      train samples: {len(train_samples)} | val samples: {len(val_samples)} | augment: {args.augment}")
    assert len(train_samples) > 500 and len(val_samples) > 100, "unexpectedly small dataset"

    env_counts = {env: sum(1 for s in train_samples if s["env"] == env) for env in ENV_KINDS}
    print("      train environment distribution:", env_counts)

    val_negatives = fixed_val_negatives(val_samples)
    val_features, val_labels = build_pair_dataset(val_samples, val_negatives)

    model = PoseRankerMLP()
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
    loss_fn = nn.BCEWithLogitsLoss()

    best_auc = -1.0
    best_state: dict | None = None
    history: list[dict] = []
    started = time.time()

    print("[2/4] Training...")
    for epoch in range(1, args.epochs + 1):
        epoch_started = time.time()
        negatives = sample_negative_indices(train_samples, rng, hard_probability=0.5)
        features, labels = build_pair_dataset(train_samples, negatives)
        permutation = np.random.permutation(len(features))
        features = features[permutation]
        labels = labels[permutation]

        model.train()
        total_loss = 0.0
        batches = 0
        correct = 0
        seen = 0
        for start in range(0, len(features), args.batch_size):
            batch_x = torch.from_numpy(features[start:start + args.batch_size])
            batch_y = torch.from_numpy(labels[start:start + args.batch_size])
            optimizer.zero_grad()
            logits = model(batch_x)
            loss = loss_fn(logits, batch_y)
            loss.backward()
            optimizer.step()
            total_loss += float(loss.item())
            batches += 1
            predictions = (torch.sigmoid(logits) >= 0.5).float()
            correct += int((predictions == batch_y).sum().item())
            seen += len(batch_y)

        val_scores = predict_scores(model, val_features)
        val_auc = float(roc_auc_score(val_labels, val_scores))
        val_accuracy = float(accuracy_score(val_labels, (val_scores >= 0.5).astype(np.float32)))
        record = {
            "epoch": epoch,
            "train_loss": round(total_loss / max(1, batches), 4),
            "train_accuracy": round(correct / max(1, seen), 4),
            "val_auc": round(val_auc, 4),
            "val_accuracy": round(val_accuracy, 4),
            "seconds": round(time.time() - epoch_started, 1),
        }
        history.append(record)
        print(f"      epoch {epoch:02d}/{args.epochs} | loss {record['train_loss']:.4f} | "
              f"train acc {record['train_accuracy']:.3f} | val AUC {record['val_auc']:.4f} | "
              f"val acc {record['val_accuracy']:.3f} | {record['seconds']}s")
        if val_auc > best_auc:
            best_auc = val_auc
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    assert best_state is not None
    model.load_state_dict(best_state)
    model.eval()

    # Final metrics with the best checkpoint.
    val_scores = predict_scores(model, val_features)
    best_accuracy = float(accuracy_score(val_labels, (val_scores >= 0.5).astype(np.float32)))

    print("[3/4] Saving PyTorch checkpoint + metrics...")
    torch.save(best_state, args.out / "pose_ranker.pt")

    # Golden feature vector for Swift parity tests.
    knowledge = load_knowledge_base(KNOWLEDGE_PATH)
    triangle = next(p for p in knowledge["poses"] if p["id"] == "triangle")
    golden_context = context_vector("urban", 1, 0.55, 0.55, 900.0, 1200.0)
    golden_pose = pose_vector_from_keypoints(triangle["keypoints"])
    golden_features = np.asarray(golden_context + golden_pose, dtype=np.float32)
    with torch.no_grad():
        golden_score = float(torch.sigmoid(model(torch.from_numpy(golden_features).unsqueeze(0))).item())

    metrics = {
        "trained_at": datetime.now(timezone.utc).isoformat(),
        "dataset": "COCO 2017 person_keypoints + captions (annotations only, CC BY 4.0)",
        "train": {**train_meta, "samples": len(train_samples), "sourceSamples": source_train_count},
        "val": {**val_meta, "samples": len(val_samples)},
        "augmentation": f"horizontal flip ({len(train_samples) / max(1, source_train_count):.1f}x train)" if args.augment else None,
        "environment_distribution": env_counts,
        "model": {"input_dim": FEATURE_DIM, "context_dim": CONTEXT_DIM, "pose_dim": POSE_DIM, "hidden": [96, 48], "dropout": 0.10},
        "best_val_auc": round(best_auc, 4),
        "val_accuracy_at_best_auc": round(best_accuracy, 4),
        "best_epoch": max(history, key=lambda r: r["val_auc"])["epoch"],
        "epochs_requested": args.epochs,
        "training_seconds": round(time.time() - started, 1),
        "seed": args.seed,
        "history": history,
    }
    (args.out / "metrics.json").write_text(json.dumps(metrics, indent=2) + "\n", encoding="utf-8")

    meta = {
        "name": "PoseContextRanker",
        "version": "1.0.0",
        "task": "Context-conditioned pose compatibility score (sigmoid)",
        "input": {"name": "features", "shape": [1, FEATURE_DIM], "dtype": "float32"},
        "output": {"name": "score", "shape": [1, 1], "dtype": "float32"},
        "context_dim": CONTEXT_DIM,
        "pose_dim": POSE_DIM,
        "environment_kinds": ENV_KINDS,
        "joint_order": JOINT_ORDER,
        "architecture": [FEATURE_DIM, 96, 48, 1],
        "activations": ["relu", "relu", "sigmoid"],
        "feature_spec": "Training/features.py (mirrored by FrameMind/Analysis/PoseFeatureBuilder.swift)",
        "knowledge_version": knowledge.get("version"),
        "trained_at": metrics["trained_at"],
    }
    (args.out / "model_meta.json").write_text(json.dumps(meta, indent=2) + "\n", encoding="utf-8")

    golden = {
        "description": "Live triangle pose from the bundled knowledge base in an urban solo context (coverage 0.55, center 0.55, 900x1200).",
        "pose_id": "triangle",
        "context": {"environment": "urban", "people": 1, "coverage": 0.55, "center_x": 0.55, "width": 900, "height": 1200},
        "feature_vector": [float(v) for v in golden_features],
        "expected_score": golden_score,
    }
    (args.out / "golden_features.json").write_text(json.dumps(golden, indent=2) + "\n", encoding="utf-8")

    print("[4/4] Done.")
    print(json.dumps({k: metrics[k] for k in ("best_val_auc", "val_accuracy_at_best_auc", "best_epoch", "training_seconds")}, indent=2))
    print("Golden score:", golden_score, "| output:", args.out)


if __name__ == "__main__":
    main()
