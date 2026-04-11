#!/usr/bin/env python3
"""
Simulation gate: load TorchScript, run inference (synthetic or repo image dataset), latency, optional golden.

AWS deployment: the ``simulation_gate`` Lambda does not run this stack; it validates neo-compiled
``model.tar.gz`` archives with tarfile + heuristics only (see ``terraform-infra/assets/simulation_gate_lambda.py``)
so the container image stays small. Use this CLI for local/CI deep checks.

Supports:
  - TorchScript: .pt / .pth from jit.save / Neo when loadable with torch.jit.load
  - Ultralytics checkpoints: yolov8n.pt-style PyTorch weights (not JIT — loaded via ultralytics.YOLO)
  - .tar.gz / .tgz: first matching .pt, .pth, .jit, or common names; archive contents listed if none found
  - --input-mode synthetic: fixed-seed randn (CI fixture self-test)
  - --input-mode images: JPEG/PNG under --images-dir (primary candidate validation)
"""
from __future__ import annotations

import argparse
import json
import logging
import sys
import tarfile
import tempfile
import time
from pathlib import Path
from typing import Any

import numpy as np
import torch
from PIL import Image

logger = logging.getLogger("simulation_gate")
logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")

IMAGE_GLOBS = ("*.jpg", "*.jpeg", "*.png", "*.JPG", "*.JPEG", "*.PNG")


def _require_model_file_exists(path: Path) -> None:
    if not path.exists():
        raise SystemExit(
            f"Model path does not exist: {path}\n"
            "  Use a real .pt or .tar.gz file. README examples like /path/to/model.pt are placeholders only.\n"
            "  Self-test from the simulation/ directory:\n"
            "    python fixtures/generate_fixture_model.py\n"
            "    python run_gate.py --model fixtures/minimal_model.pt --input-mode synthetic \\\n"
            "      --golden golden/fixture_expected.json"
        )
    if not path.is_file():
        raise SystemExit(f"Model path is not a file: {path}")


def _torchscript_member_priority(name: str) -> tuple[int, int]:
    """Lower = better. Neo/SageMaker bundles may use .pth or nested names without .pt."""
    base = name.rstrip("/").split("/")[-1].lower()
    ln = len(name)
    if name.endswith(".pt"):
        return (0 if base == "model.pt" else 1, ln)
    if name.endswith(".pth"):
        return (2, ln)
    if name.endswith(".jit"):
        return (3, ln)
    if base in ("model", "weights", "resnet18_traced", "compiled_model"):
        return (4, ln)
    return (99, ln)


def _find_pt_in_tar(archive: Path, tmp: Path) -> Path:
    with tarfile.open(archive, "r:*") as tf:
        files = [m for m in tf.getmembers() if m.isfile()]
        candidates = [m for m in files if _torchscript_member_priority(m.name)[0] < 99]
        if not candidates:
            names = [m.name for m in files[:30]]
            extra = "" if len(files) <= 30 else f" … (+{len(files) - 30} more)"
            raise FileNotFoundError(
                f"No TorchScript-looking file in {archive} (expected .pt, .pth, or common names). "
                f"Files in archive:{extra}\n  " + "\n  ".join(names)
            )
        candidates.sort(key=lambda m: _torchscript_member_priority(m.name))
        chosen = candidates[0]
        logger.info("Using archive member: %s", chosen.name)
        if sys.version_info >= (3, 12):
            tf.extract(chosen, path=tmp, filter="data")
        else:
            tf.extract(chosen, path=tmp)
        return Path(tmp) / chosen.name


def _resolve_model_path(path: Path) -> Path:
    path = path.expanduser().resolve()
    _require_model_file_exists(path)
    if path.suffix == ".pt":
        return path
    if path.suffix == ".gz" or ".tar" in path.suffixes:
        tmp = Path(tempfile.mkdtemp(prefix="sim-gate-"))
        return _find_pt_in_tar(path, tmp)
    raise ValueError(f"Unsupported model path: {path}")


def _load_inference_model(resolved: Path) -> tuple[Any, str]:
    """
    Prefer TorchScript; fall back to Ultralytics YOLO for native .pt checkpoints
    (e.g. yolov8n.pt — PyTorch weights, not jit.save format).
    """
    try:
        m = torch.jit.load(str(resolved), map_location="cpu")
        m.eval()
        logger.info("Loaded TorchScript from %s", resolved)
        return m, "jit"
    except Exception as exc:
        logger.info("torch.jit.load failed (%s); trying Ultralytics YOLO…", type(exc).__name__)

    try:
        from ultralytics import YOLO
    except ImportError as ie:
        raise RuntimeError(
            "Model is not TorchScript and ultralytics is not installed. "
            "For YOLO .pt checkpoints: pip install ultralytics. "
            "For JIT-only: export with torch.jit.trace/script."
        ) from ie

    yolo = YOLO(str(resolved))
    yolo.model.eval()
    logger.info("Loaded Ultralytics checkpoint from %s", resolved)
    return yolo.model, "ultralytics"


def _forward(model: Any, x: torch.Tensor) -> torch.Tensor:
    """Single tensor out for latency/golden; YOLO may return list/tuple of tensors."""
    with torch.no_grad():
        raw = model(x)
    if isinstance(raw, torch.Tensor):
        return raw
    if isinstance(raw, (list, tuple)):
        for item in raw:
            if isinstance(item, torch.Tensor) and item.numel() > 0:
                return item
        raise RuntimeError("Forward returned no non-empty tensors")
    raise RuntimeError(f"Unexpected forward output: {type(raw)}")


def _inference_batch(model: Any, x: torch.Tensor) -> torch.Tensor:
    return _forward(model, x)


def _load_image_batch(path: Path) -> torch.Tensor:
    """RGB, resize to 640x640, float [0,1], shape [1,3,640,640]."""
    img = Image.open(path).convert("RGB")
    img = img.resize((640, 640), Image.Resampling.BILINEAR)
    t = torch.from_numpy(np.array(img, dtype=np.float32) / 255.0)
    t = t.permute(2, 0, 1).unsqueeze(0)
    return t


def _list_image_paths(images_dir: Path) -> list[Path]:
    paths: list[Path] = []
    for pat in IMAGE_GLOBS:
        paths.extend(images_dir.glob(pat))
    out = sorted({p.resolve() for p in paths})
    if not out:
        raise FileNotFoundError(f"No images matching {IMAGE_GLOBS} under {images_dir}")
    return out


def _check_output_sane(out: torch.Tensor, *, label: str) -> None:
    if out.numel() == 0:
        raise RuntimeError(f"{label}: empty output")
    if not torch.isfinite(out).all():
        raise RuntimeError(f"{label}: non-finite outputs")
    logger.info("%s output shape %s", label, tuple(out.shape))


def run_gate_synthetic(
    model_path: Path,
    *,
    seed: int = 42,
    warmup: int = 1,
    timed_runs: int = 5,
    max_latency_ms: float = 5000.0,
    golden_path: Path | None = None,
    rtol: float = 1e-4,
    atol: float = 1e-5,
) -> dict[str, Any]:
    resolved = _resolve_model_path(model_path)
    logger.info("Loading model from %s (synthetic input)", resolved)
    model, _kind = _load_inference_model(resolved)

    torch.manual_seed(seed)
    x = torch.randn(1, 3, 640, 640)

    for _ in range(warmup):
        _inference_batch(model, x)

    latencies_ms: list[float] = []
    out: torch.Tensor | None = None
    for _ in range(timed_runs):
        t0 = time.perf_counter()
        out = _inference_batch(model, x)
        latencies_ms.append((time.perf_counter() - t0) * 1000.0)

    assert out is not None
    _check_output_sane(out, label="Synthetic")

    p95 = sorted(latencies_ms)[int(0.95 * (len(latencies_ms) - 1))]
    p50 = sorted(latencies_ms)[len(latencies_ms) // 2]
    logger.info("Latency ms: p50=%.3f p95=%.3f (n=%d)", p50, p95, timed_runs)

    if p95 > max_latency_ms:
        raise RuntimeError(f"p95 latency {p95:.3f}ms exceeds max {max_latency_ms}ms")

    result: dict[str, Any] = {
        "ok": True,
        "input_mode": "synthetic",
        "output_shape": list(out.shape),
        "latency_ms_p50": p50,
        "latency_ms_p95": p95,
    }

    if golden_path and golden_path.is_file():
        spec = json.loads(golden_path.read_text())
        if spec.get("input_mode") == "images":
            raise RuntimeError("Golden file is for input_mode=images; use a synthetic golden for --input-mode synthetic")
        expected = torch.tensor(spec["output"], dtype=torch.float32).reshape_as(out)
        if not torch.allclose(out, expected, rtol=rtol, atol=atol):
            diff = (out - expected).abs().max().item()
            raise RuntimeError(f"Golden mismatch (max abs diff {diff}, rtol={rtol}, atol={atol})")
        logger.info("Golden regression check passed")

    return result


def run_gate_images(
    model_path: Path,
    *,
    images_dir: Path,
    warmup: int = 1,
    timed_runs: int = 3,
    max_latency_ms: float = 5000.0,
    golden_path: Path | None = None,
    rtol: float = 1e-4,
    atol: float = 1e-5,
) -> dict[str, Any]:
    resolved = _resolve_model_path(model_path)
    images_dir = images_dir.expanduser().resolve()
    if not images_dir.is_dir():
        raise SystemExit(f"Images directory not found: {images_dir}")

    paths = _list_image_paths(images_dir)
    logger.info("Candidate mode: %d images from %s", len(paths), images_dir)

    logger.info("Loading model from %s (real images)", resolved)
    model, _kind = _load_inference_model(resolved)

    tensors = [_load_image_batch(p) for p in paths]

    # Warmup on first image
    for _ in range(warmup):
        _inference_batch(model, tensors[0])

    latencies_ms: list[float] = []
    outputs: list[torch.Tensor] = []

    for ti, img_path in enumerate(paths):
        x = tensors[ti]
        for _ in range(timed_runs):
            t0 = time.perf_counter()
            out = _inference_batch(model, x)
            latencies_ms.append((time.perf_counter() - t0) * 1000.0)
        outputs.append(out)
        _check_output_sane(out, label=f"Image {img_path.name}")

    p95 = sorted(latencies_ms)[int(0.95 * (len(latencies_ms) - 1))]
    p50 = sorted(latencies_ms)[len(latencies_ms) // 2]
    logger.info(
        "Latency ms (per forward, all images×runs): p50=%.3f p95=%.3f (samples=%d)",
        p50,
        p95,
        len(latencies_ms),
    )

    if p95 > max_latency_ms:
        raise RuntimeError(f"p95 latency {p95:.3f}ms exceeds max {max_latency_ms}ms")

    result: dict[str, Any] = {
        "ok": True,
        "input_mode": "images",
        "image_count": len(paths),
        "latency_ms_p50": p50,
        "latency_ms_p95": p95,
    }

    if golden_path and golden_path.is_file():
        spec = json.loads(golden_path.read_text())
        if spec.get("input_mode") != "images":
            raise RuntimeError("Golden file is not for input_mode=images (missing input_mode: images)")
        golden_entries = {entry["name"]: entry["output"] for entry in spec["per_image"]}
        for img_path, out in zip(paths, outputs, strict=True):
            name = img_path.name
            if name not in golden_entries:
                raise RuntimeError(f"Golden file missing entry for image {name!r}")
            expected = torch.tensor(golden_entries[name], dtype=torch.float32).reshape_as(out)
            if not torch.allclose(out, expected, rtol=rtol, atol=atol):
                diff = (out - expected).abs().max().item()
                raise RuntimeError(f"Golden mismatch for {name} (max abs diff {diff})")
        logger.info("Golden regression check passed (%d images)", len(paths))

    return result


def main() -> None:
    p = argparse.ArgumentParser(description="Simulation gate for compiled TorchScript models")
    p.add_argument("--model", type=Path, required=True, help="Path to .pt or model.tar.gz")
    p.add_argument(
        "--input-mode",
        choices=("synthetic", "images"),
        default="synthetic",
        help="synthetic = CI fixture-style randn; images = JPEG/PNG under --images-dir (candidate validation)",
    )
    p.add_argument(
        "--images-dir",
        type=Path,
        default=None,
        help="Directory of images (default: <simulation>/test_assets/images when omitted)",
    )
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--warmup", type=int, default=1)
    p.add_argument("--timed-runs", type=int, default=5)
    p.add_argument("--max-latency-ms", type=float, default=5000.0)
    p.add_argument("--golden", type=Path, help="JSON golden for regression (format matches input-mode)")
    p.add_argument("--rtol", type=float, default=1e-4)
    p.add_argument("--atol", type=float, default=1e-5)
    p.add_argument("--dump-golden", action="store_true", help="Print golden JSON to stdout for this model/input")
    args = p.parse_args()

    script_dir = Path(__file__).resolve().parent
    images_dir = args.images_dir or (script_dir / "test_assets" / "images")

    if args.timed_runs < 1:
        raise SystemExit("--timed-runs must be >= 1")

    resolved = _resolve_model_path(args.model)
    model, _kind = _load_inference_model(resolved)

    if args.dump_golden:
        if args.input_mode == "synthetic":
            torch.manual_seed(args.seed)
            x = torch.randn(1, 3, 640, 640)
            with torch.no_grad():
                out = model(x)
            payload: dict[str, Any] = {
                "input_mode": "synthetic",
                "output": out.detach().cpu().flatten().tolist(),
            }
        else:
            paths = _list_image_paths(images_dir)
            per_image: list[dict[str, Any]] = []
            for path in paths:
                x = _load_image_batch(path)
                with torch.no_grad():
                    out = model(x)
                per_image.append(
                    {
                        "name": path.name,
                        "output": out.detach().cpu().flatten().tolist(),
                    }
                )
            payload = {"input_mode": "images", "per_image": per_image}
        print(json.dumps(payload, indent=2))
        return

    try:
        if args.input_mode == "synthetic":
            run_gate_synthetic(
                args.model,
                seed=args.seed,
                warmup=args.warmup,
                timed_runs=args.timed_runs,
                max_latency_ms=args.max_latency_ms,
                golden_path=args.golden,
                rtol=args.rtol,
                atol=args.atol,
            )
        else:
            run_gate_images(
                args.model,
                images_dir=images_dir,
                warmup=args.warmup,
                timed_runs=args.timed_runs,
                max_latency_ms=args.max_latency_ms,
                golden_path=args.golden,
                rtol=args.rtol,
                atol=args.atol,
            )
    except Exception as exc:
        logger.error("GATE FAILED: %s", exc)
        sys.exit(1)
    logger.info("GATE PASSED")


if __name__ == "__main__":
    main()
