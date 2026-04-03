# Simulation gate (v1)

Lightweight **CI** check that a compiled **TorchScript** model loads, runs inference on CPU, meets a **latency** budget, and (optionally) matches a **golden** output tensor. Intended as a **promotion gate** before OTA, not a replacement for device testing.

## What runs today

| Piece | Role |
| ----- | ---- |
| [`fixtures/generate_fixture_model.py`](fixtures/generate_fixture_model.py) | Builds a tiny `TinyConvNet` TorchScript artifact aligned with [`terraform-infra/assets/train.py`](../terraform-infra/assets/train.py) (same architecture). |
| [`run_gate.py`](run_gate.py) | `torch.jit.load`, fixed-seed synthetic input `1×3×640×640`, warmup + timed runs, `p95` latency cap, optional `--golden` regression. |
| [`golden/fixture_expected.json`](golden/fixture_expected.json) | Expected logits for the **fixture** model + default seed (regression signal). |

GitHub Actions: [`.github/workflows/simulation-gate.yml`](../.github/workflows/simulation-gate.yml).

## Mocked / simplified vs production

- **CPU only** — no GPU, no Neo runtime, no ARM edge device.
- **Synthetic input** — not real camera images; deterministic `torch.randn` (seed 42).
- **Fixture model** — minimal conv net for CI; production models come from SageMaker + Neo and may differ in size and latency.
- **Golden file** — captures numeric outputs for the fixture only; real promotion should add a golden generated from a **candidate** artifact (or bounds checks).
- **Greengrass / YOLO path** — not exercised here; [`terraform-infra/assets/robot_vision.py`](../terraform-infra/assets/robot_vision.py) remains the device integration layer.

## Local run

```bash
cd simulation
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python fixtures/generate_fixture_model.py
python run_gate.py --model fixtures/minimal_model.pt --golden golden/fixture_expected.json --rtol 1e-3 --atol 1e-4
```

Real artifact (`.pt` or OTA-style `.tar.gz` with a `.pt` inside):

```bash
python run_gate.py --model /path/to/model.pt --max-latency-ms 20000
# After capturing baseline:
python run_gate.py --model /path/to/model.pt --dump-golden > golden/candidate.json
```

## Future: wire as OTA promotion gate

1. **Trigger** after Neo compilation succeeds (e.g. EventBridge → Lambda or CI job that downloads `s3://.../model.tar.gz`).
2. **Run** `run_gate.py` against the new artifact with **stricter** `--max-latency-ms` and a **golden** derived from a blessed baseline or validation set.
3. **Block** `CreateDeployment` / OTA step unless the gate exits 0 (artifact stored in S3 + gate result in DynamoDB or SSM parameter).

No Terraform changes are required for this v1; integration is orchestration-only.

