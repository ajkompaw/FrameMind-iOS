#!/usr/bin/env python3
"""Exports the trained PoseContextRanker MLP to a legacy Core ML .mlmodel.

The PyTorch -> coremltools converter needs native MIL blobs that are not available in
this Windows environment, so the two ReLU hidden layers are written directly into a
NeuralNetwork spec with `NeuralNetworkBuilder`. The exported graph is exactly:

    features[63] -> innerProduct(96) -> ReLU -> innerProduct(48) -> ReLU
                 -> innerProduct(1)  -> sigmoid -> score[1]

Run (with the coremltools overlay on PYTHONPATH):
  python Training/export_coreml.py
"""
from __future__ import annotations

import argparse
import json
import shutil
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_PT = ROOT / "Training" / "artifacts" / "pose_ranker.pt"
DEFAULT_OUT = ROOT / "Training" / "artifacts" / "PoseContextRanker.mlmodel"
APP_MODEL = ROOT / "FrameMind" / "Resources" / "Models" / "PoseContextRanker.mlmodel"
META_PATH = ROOT / "Training" / "artifacts" / "model_meta.json"
GOLDEN_PATH = ROOT / "Training" / "artifacts" / "golden_features.json"


def load_state_dict(pt_path: Path) -> dict[str, np.ndarray]:
    import torch

    try:
        state = torch.load(pt_path, map_location="cpu", weights_only=True)
    except TypeError:
        state = torch.load(pt_path, map_location="cpu")
    return {key: value.detach().cpu().numpy().astype(np.float32) for key, value in state.items()}


def numpy_reference(state: dict[str, np.ndarray], features: np.ndarray) -> float:
    """Exact NumPy mirror of the exported graph (used for parity assertions)."""
    x = np.asarray(features, dtype=np.float32).reshape(-1)
    h1 = np.maximum(state["fc1.weight"] @ x + state["fc1.bias"], 0.0)
    h2 = np.maximum(state["fc2.weight"] @ h1 + state["fc2.bias"], 0.0)
    logit = float(np.sum(state["fc3.weight"].reshape(-1) * h2) + state["fc3.bias"].reshape(-1)[0])
    return float(1.0 / (1.0 + np.exp(-logit)))


def build_model(state: dict[str, np.ndarray]):
    from coremltools.models import datatypes
    from coremltools.models.neural_network import NeuralNetworkBuilder

    w1, b1 = state["fc1.weight"], state["fc1.bias"]
    w2, b2 = state["fc2.weight"], state["fc2.bias"]
    w3, b3 = state["fc3.weight"], state["fc3.bias"]
    input_dim, hidden1 = w1.shape[1], w1.shape[0]
    hidden2 = w2.shape[0]

    builder = NeuralNetworkBuilder(
        input_features=[("features", datatypes.Array(input_dim))],
        output_features=[("score", datatypes.Array(1))],
        disable_rank5_shape_mapping=True,
        use_float_arraytype=True,
    )
    builder.add_inner_product(
        name="fc1",
        W=w1,
        b=b1,
        input_channels=input_dim,
        output_channels=hidden1,
        has_bias=True,
        input_name="features",
        output_name="fc1_out",
    )
    builder.add_activation(
        name="relu1",
        non_linearity="RELU",
        input_name="fc1_out",
        output_name="relu1_out",
    )
    builder.add_inner_product(
        name="fc2",
        W=w2,
        b=b2,
        input_channels=hidden1,
        output_channels=hidden2,
        has_bias=True,
        input_name="relu1_out",
        output_name="fc2_out",
    )
    builder.add_activation(
        name="relu2",
        non_linearity="RELU",
        input_name="fc2_out",
        output_name="relu2_out",
    )
    builder.add_inner_product(
        name="fc3",
        W=w3,
        b=b3,
        input_channels=hidden2,
        output_channels=1,
        has_bias=True,
        input_name="relu2_out",
        output_name="fc3_out",
    )
    builder.add_activation(
        name="sigmoid",
        non_linearity="SIGMOID",
        input_name="fc3_out",
        output_name="score",
    )
    return builder.spec


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--pt", type=Path, default=DEFAULT_PT)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    parser.add_argument("--app-model", type=Path, default=APP_MODEL)
    parser.add_argument("--no-copy", action="store_true")
    args = parser.parse_args()

    import coremltools as ct

    state = load_state_dict(args.pt)
    spec = build_model(state)
    model = ct.models.MLModel(spec, skip_model_load=True)

    # Interface metadata for docs and app transparency.
    spec.description.metadata.shortDescription = (
        "FrameMind PoseContextRanker: context-conditioned pose compatibility (sigmoid)."
    )
    spec.description.metadata.versionString = "1.0.0"
    spec.description.metadata.author = "FrameMind contributors"
    spec.description.metadata.license = "MIT (model weights); COCO 2017 annotations CC BY 4.0"
    spec.description.input[0].shortDescription = (
        "63 float32 features: 24-d context vector + 13 torso-normalized COCO keypoints (x, y, visible)."
    )
    spec.description.output[0].shortDescription = "Compatibility score in 0...1 (sigmoid)."

    args.out.parent.mkdir(parents=True, exist_ok=True)
    model.save(str(args.out))

    # Reload the saved spec to verify graph integrity without a runtime on Windows.
    reloaded = ct.models.MLModel(str(args.out), skip_model_load=True)
    layers = [layer.name for layer in reloaded.get_spec().neuralNetwork.layers]
    expected_layers = ["fc1", "relu1", "fc2", "relu2", "fc3", "sigmoid"]
    assert layers == expected_layers, f"unexpected layers: {layers}"
    input_shape = list(reloaded.get_spec().description.input[0].type.multiArrayType.shape)
    output_shape = list(reloaded.get_spec().description.output[0].type.multiArrayType.shape)
    dtype_in = reloaded.get_spec().description.input[0].type.multiArrayType.dataType
    dtype_out = reloaded.get_spec().description.output[0].type.multiArrayType.dataType

    parity = None
    if GOLDEN_PATH.exists():
        golden = json.loads(GOLDEN_PATH.read_text(encoding="utf-8"))
        parity = numpy_reference(state, np.asarray(golden["feature_vector"], dtype=np.float32))
        assert abs(parity - golden["expected_score"]) < 1e-5, (parity, golden["expected_score"])

    print("Exported", args.out, f"({args.out.stat().st_size:,} bytes)")
    print("Layers:", layers)
    print("Input shape:", input_shape, "dtype:", dtype_in, "| Output shape:", output_shape, "dtype:", dtype_out)
    if parity is not None:
        print("Golden parity:", parity, "vs PyTorch", golden["expected_score"])

    if not args.no_copy:
        args.app_model.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(args.out, args.app_model)
        print("Copied to app bundle:", args.app_model)


if __name__ == "__main__":
    main()
