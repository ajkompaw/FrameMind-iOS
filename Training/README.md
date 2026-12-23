# FrameMind Core ML Training Pipeline

This folder trains the **only neural model** FrameMind ships:
`FrameMind/Resources/Models/PoseContextRanker.mlmodel`, a small multi-layer
perceptron that scores **how well a pose shape fits a scene context**.

It is trained from real, licensed annotations and runs fully on-device through Core ML.
No COCO images are downloaded, stored or redistributed — only the 2017 annotation JSON
files are used.

## 1. Data & license

| File | What we use | License |
|---|---|---|
| `person_keypoints_train2017.json` / `person_keypoints_val2017.json` | 17-joint human poses (`keypoints`, `num_keypoints`, `bbox`) and image sizes | COCO annotations: **CC BY 4.0** |
| `captions_train2017.json` / `captions_val2017.json` | Caption text reduced to 8 environment buckets + `unknown` | COCO annotations: **CC BY 4.0** |

COCO images carry their own Flickr licenses and are **not downloaded** by this pipeline.
Dataset page: <https://cocodataset.org/#download>.

Download only the annotations zip (about 241 MB):

```bash
curl -L -o annotations_trainval2017.zip \
  http://images.cocodataset.org/annotations/annotations_trainval2017.zip
# The archive already has an annotations/ folder; extract only the four JSON files:
unzip annotations_trainval2017.zip \
  'annotations/person_keypoints_train2017.json' \
  'annotations/person_keypoints_val2017.json' \
  'annotations/captions_train2017.json' \
  'annotations/captions_val2017.json'
```

## 2. Inputs / outputs

The model interface is defined once in `features.py` and mirrored in Swift by
`FrameMind/Analysis/PoseFeatureBuilder.swift`:

- **Input `features[63]`** (`float32`)
  - `context[24]`: environment one-hot (9), people bucket (solo/duo/group, 3), framing
    bucket (close/half/full, 3), open-space side (left/right/center, 3), orientation
    (portrait/square/landscape, 3), then coverage, normalized people count and absolute
    center offset.
  - `pose[39]`: 13 COCO joints (`nose`, shoulders, elbows, wrists, hips, knees, ankles) as
    `(x, y, visible)`, torso-normalized around the midpoint of shoulder/hip centers and
    scaled by shoulder-to-hip distance, clamped to ±4.
- **Output `score[1]`** (`float32`): sigmoid probability that this context + pose is a
  real, compatible pair (0…1).

Training task: **positive** pairs are real poses from real photos; **negatives** re-pair
the same context with a random pose (50%) or with a pose from another photo in the same
environment bucket (50%, hard negative). Because each pose appears as both positive and
negative, the MLP must learn context × pose interactions rather than a pose-only prior.

## 3. Training

```bash
python -m pip install -r Training/requirements.txt
python Training/train_pose_ranker.py \
  --annotations ./annotations \
  --out Training/artifacts \
  --epochs 12
```

- Architecture: `63 -> 96 -> 48 -> 1`, ReLU hidden layers, dropout 0.10, sigmoid output.
- Optimizer: AdamW, lr `1.5e-3`, weight decay `1e-4`, batch 512, BCE-with-logits.
- Augmentation (on by default, `--no-augment` disables): horizontal flip of both the pose
  vector (swap L/R joints, negate x) and the context vector (swap left/right open side).
- Training samples: all valid filtered COCO train person images (plus flipped copies),
  capped at 90,000; validation: all filtered COCO val person images (no flip, fixed
  same-environment negatives).
- `Training/artifacts/metrics.json` records the full per-epoch history, dataset counts,
  augment flag, environment distribution, seed and wall time.

## 4. Core ML export

```bash
python Training/export_coreml.py
```

Because the PyTorch→Core ML converter needs native MIL blob libraries that are not
available in the Windows environment where this repo was prepared, `export_coreml.py`
writes the weights directly into a legacy **NeuralNetwork** Core ML spec using
`coremltools.models.neural_network.NeuralNetworkBuilder`:

```
features[63] -> innerProduct(96) -> ReLU -> innerProduct(48) -> ReLU
             -> innerProduct(1)  -> sigmoid -> score[1]
```

The script:

1. Loads `Training/artifacts/pose_ranker.pt`.
2. Builds the Core ML spec with metadata and float32 arrays.
3. Reloads the `.mlmodel` spec and asserts the layer list and shapes.
4. Recomputes the golden vector with NumPy and asserts parity with the PyTorch score.
5. Copies the model to `FrameMind/Resources/Models/PoseContextRanker.mlmodel`.

At build time Xcode compiles it to `PoseContextRanker.mlmodelc`; the app loads it with
`PoseContextModel` (`CoreML`), runs it on all pose candidates, and blends the score with
curated priors and scanned context in `PoseRanker` (see `Training/MODEL_CARD.md`).

## 5. Artifacts

| File | Purpose |
|---|---|
| `artifacts/pose_ranker.pt` | Best PyTorch checkpoint (state dict) |
| `artifacts/PoseContextRanker.mlmodel` | Exported Core ML model (copied into app resources) |
| `artifacts/metrics.json` | Epoch history, validation metrics, dataset counts |
| `artifacts/model_meta.json` | Interface and layer spec for parity checks |
| `artifacts/golden_features.json` | One context+pose vector and its expected PyTorch score; both the Python export check and `TrainingPipelineTests` verify parity |
| `MODEL_CARD.md` | Model card: intended use, metrics, limitations |

## 6. Local verification without Xcode

On Windows we verified:

- `Training/features.py` + `train_pose_ranker.py` + `export_coreml.py` run end-to-end.
- The exported `.mlmodel` reloads in `coremltools` with layers
  `['fc1', 'relu1', 'fc2', 'relu2', 'fc3', 'sigmoid']`, input shape `[63]`, output `[1]`.
- NumPy parity matches the PyTorch golden score within `2e-7`.

Runtime execution of the `.mlmodel` requires macOS/iOS Core ML; `TrainingPipelineTests`
runs that parity check on the Simulator/device when Xcode is available.
