#!/usr/bin/env python3
"""
Simulation gate v1: load TorchScript, run headless inference, measure latency, optional golden regression.

Supports:
  - .pt TorchScript (Neo / SageMaker training output style)
  - .tar.gz containing a single *.pt at any depth (OTA-style bundle)

Not production Greengrass inference; CPU-only sanity check before OTA promotion.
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

import torch

logger = logging.getLogger("simulation_gate")
logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")


def _find_pt_in_tar(archive: Path, tmp: Path) -> Path:
    with tarfile.open(archive, "r:*") as tf:
        members = [m for m in tf.getmembers() if m.isfile() and m.name.endswith(".pt")]
        if not members:
            raise FileNotFoundError(f"No .pt member in {archive}")
        # Prefer shallow model.pt
        members.sort(key=lambda m: (m.name != "model.pt", len(m.name)))
        if sys.version_info >= (3, 12):
            tf.extract(members[0], path=tmp, filter="data")
        else:
            tf.extract(members[0], path=tmp)
        return Path(tmp) / members[0].name


def _resolve_model_path(path: Path) -> Path:
    path = path.resolve()
    if path.suffix == ".pt":
        return path
    if path.suffix == ".gz" or ".tar" in path.suffixes:
        tmp = Path(tempfile.mkdtemp(prefix="sim-gate-"))
        return _find_pt_in_tar(path, tmp)
    raise ValueError(f"Unsupported model path: {path}")


def _inference_batch(model: torch.jit.ScriptModule, x: torch.Tensor) -> torch.Tensor:
    with torch.no_grad():
        return model(x)


def run_gate(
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
    logger.info("Loading TorchScript from %s", resolved)
    model = torch.jit.load(str(resolved), map_location="cpu")
    model.eval()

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
    if not torch.isfinite(out).all():
        raise RuntimeError("Non-finite outputs")

    p95 = sorted(latencies_ms)[int(0.95 * (len(latencies_ms) - 1))]
    p50 = sorted(latencies_ms)[len(latencies_ms) // 2]
    logger.info("Latency ms: p50=%.3f p95=%.3f (n=%d)", p50, p95, timed_runs)

    if p95 > max_latency_ms:
        raise RuntimeError(f"p95 latency {p95:.3f}ms exceeds max {max_latency_ms}ms")

    result: dict[str, Any] = {
        "ok": True,
        "output_shape": list(out.shape),
        "latency_ms_p50": p50,
        "latency_ms_p95": p95,
    }

    if golden_path and golden_path.is_file():
        spec = json.loads(golden_path.read_text())
        expected = torch.tensor(spec["output"], dtype=torch.float32).reshape_as(out)
        if not torch.allclose(out, expected, rtol=rtol, atol=atol):
            diff = (out - expected).abs().max().item()
            raise RuntimeError(f"Golden mismatch (max abs diff {diff}, rtol={rtol}, atol={atol})")
        logger.info("Golden regression check passed")

    return result


def main() -> None:
    p = argparse.ArgumentParser(description="Simulation gate for compiled TorchScript models")
    p.add_argument("--model", type=Path, required=True, help="Path to .pt or model.tar.gz")
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--warmup", type=int, default=1)
    p.add_argument("--timed-runs", type=int, default=5)
    p.add_argument("--max-latency-ms", type=float, default=5000.0)
    p.add_argument("--golden", type=Path, help="JSON with expected output tensor (list) for regression")
    p.add_argument("--rtol", type=float, default=1e-4)
    p.add_argument("--atol", type=float, default=1e-5)
    p.add_argument("--dump-golden", action="store_true", help="Print golden JSON for this model/input to stdout")
    args = p.parse_args()

    resolved = _resolve_model_path(args.model)
    model = torch.jit.load(str(resolved), map_location="cpu")
    model.eval()
    torch.manual_seed(args.seed)
    x = torch.randn(1, 3, 640, 640)
    with torch.no_grad():
        out = model(x)

    if args.dump_golden:
        payload = {"output": out.detach().cpu().flatten().tolist()}
        print(json.dumps(payload, indent=2))
        return

    try:
        run_gate(
            args.model,
            seed=args.seed,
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
