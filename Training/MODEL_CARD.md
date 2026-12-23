# Model Card — PoseContextRanker

| | |
|---|---|
| **Model** | `PoseContextRanker` v1.0.0 |
| **File** | `FrameMind/Resources/Models/PoseContextRanker.mlmodel` (43,714 bytes) |
| **Task** | Predict how well a pose shape fits a scene context (binary compatibility → sigmoid score 0…1) |
| **Architecture** | MLP: `63 → 96 → 48 → 1`, ReLU hidden layers, dropout 0.10 during training, sigmoid output |
| **Input** | `features[63]` float32: 24-d context vector + 13 torso-normalized joints × `(x, y, visible)` (39-d) |
| **Output** | `score[1]` float32 in 0…1 |
| **Runtime** | Bundled in the app, executed on-device with Core ML (`PoseContextModel`), no network |
| **Trained** | 2026-12-23T16:55:15Z (UTC), pipeline in this folder |
| **License** | Weights + code: MIT. Training annotations: CC BY 4.0 (COCO) |

## Intended use

`PoseContextRanker` is one signal inside FrameMind's `PoseRanker`. For each of the 25
bundled pose plans, the app builds a 63-float vector from the live scene and the pose and
asks the model for a compatibility score. That score is blended with:

- curated style/intent priors (from the bundled knowledge base),
- detected outfit family (formal / casual / street / cosplay / athletic / outerwear),
- scanned environment (nature / urban / beach / café / indoor / night / stage / plain),
- composition geometry (leading lines, vanishing point, symmetry, natural frame, open side),
- sun/shade placement read.

The result chooses the dashed (or animated) pose ghost, the pose cards in Aesthetic Studio,
the 3D ghost in AR pose placement, and the pose coaching cue.

**Not intended for:** identity recognition, demographic inference, medical/health use,
content moderation, estimating real-world fitness or motion quality, or judging
professional aesthetic quality.

## Training data

Source: **COCO 2017 annotations only** — `person_keypoints_{train,val}2017.json` and
`captions_{train,val}2017.json` from <https://cocodataset.org/#download>.
No COCO images were downloaded, stored or redistributed. Captions were used only to bucket
each photo into environment keywords.

| Split | Person images with usable pose + caption | Keypoint annotations | Caption annotations |
|---|---|---|---|
| Train (source) | 51,234 (from 53,044 images with a valid person) | 262,465 | 591,753 |
| Train (after augmentation / sampling) | 90,000 | — | — |
| Validation | 2,117 (held-out, no augmentation) | 11,004 | 25,014 |

Filtering: non-crowd COCO `person` annotations with `num_keypoints >= 5`; one primary
subject per image chosen as the largest significant box; samples need at least 4 of the
13 modeled joints after conversion.

Augmentation: horizontal flip (swap L/R joints, negate torso-normalized x, swap
left/right open-side context) doubles the pool; 90,000 samples were drawn for the final run.

### Label definition

The model is trained on **pairs**:

- **Positive:** a real person's pose vector paired with that photo's context vector.
- **Negative:** the same context paired with a mismatched pose — 50% from another photo in
  the same coarse environment bucket (hard), 50% random (easy).

Each pose appears as both positive and negative, forcing the network to learn context ×
pose interactions instead of a pose-only prior. This is a self-supervised compatibility
objective derived from dataset co-occurrence; it is not a human preference label.

## Training configuration

- Optimizer: AdamW (lr `1.5e-3`, weight decay `1e-4`), batch size 512, BCE-with-logits.
- Epochs: 12; best checkpoint selected by validation ROC-AUC (epoch 9).
- Seed: 42. Training time: 441.6 s on CPU (Windows host, PyTorch 2.15.0+cpu).
- Export: `Training/export_coreml.py` builds a legacy NeuralNetwork Core ML spec with
  `NeuralNetworkBuilder` (innerProduct → ReLU → innerProduct → ReLU → innerProduct → sigmoid)
  and copies it into the app bundle.

## Evaluation (held-out COCO 2017 val; fixed mismatched negatives)

| Metric | Value |
|---|---|
| Validation ROC-AUC | **0.7897** |
| Validation accuracy @ 0.5 | **0.7156** |
| Best epoch | 9 / 12 |
| Golden vector score (PyTorch) | 0.5108265 |
| Golden vector score (NumPy mirror) | 0.5108264 |
| Core ML layer check | `['fc1', 'relu1', 'fc2', 'relu2', 'fc3', 'sigmoid']`, input shape `[63]`, output `[1]`, float32 |

The validation pair set is constructed with same-environment negatives for every image, so
it measures how well the model separates a real pose from a *plausible but wrong* pose in
the same kind of place, not a random easy negative.

**Reproduce:** run `train_pose_ranker.py` and `export_coreml.py`; see `Training/README.md`.
Full epoch history is in `artifacts/metrics.json`.

## Limitations & bias

- **Domain:** COCO is a general-purpose dataset of everyday photos (people, sports, indoor
  scenes, streets). It under-represents high-fashion editorial, staged cosplay, varied body
  types, disability, and regions beyond COCO's photo sources. The model can inherit those
  biases in which poses/contexts are considered "compatible."
- **Labels:** Compatibility is inferred from co-occurrence + random mismatch, not from
  photographer ratings. High score means "looks like a real pose for this kind of scene,"
  not "beautiful portrait."
- **Pose representation:** 13 torso-normalized 2D joints from the primary person; no hands,
  feet orientation, face, props, depth or clothing shape. Dynamic poses are scored by their
  authored static keypoints; the model does not evaluate motion itself.
- **Outfit/environment noise:** context comes from Apple Vision `ClassifyImageRequest`
  labels mapped through keyword buckets (not a learned outfit model), and from face/pose
  boxes. Misclassified context changes the model input.
- **Scores are not calibrated probabilities** of user preference; they are sigmoid
  outputs used for relative ranking and blended with curated priors.

## Privacy & licensing

- Inference is fully on-device through Core ML. No input, image, or score leaves the phone.
- COCO annotations: **CC BY 4.0**, © COCO Consortium. COCO images: not downloaded or
  redistributed; captions are not redistributed (only derived environment buckets used
  during training).
- Weights and training code in this repository: MIT License.
