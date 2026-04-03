# Simulation gate

CPU checks on **TorchScript** artifacts: model load, inference, latency, optional **golden** regression. **`--input-mode images`** (repo JPEGs) is the primary **candidate** validation path; **`--input-mode synthetic`** is the **CI fixture self-test**.

## Modes

| `--input-mode` | When to use | Golden |
| ---------------- | ----------- | ------ |
| **`images`** | Real candidate `.pt` / `.tar.gz` + [`test_assets/images/`](test_assets/images/) | Optional `--golden` (see [`golden/candidate_images_fixture.json`](golden/candidate_images_fixture.json) for TinyConvNet + these images) |
| **`synthetic`** | Fast regression; generated [`fixtures/minimal_model.pt`](fixtures/minimal_model.pt) in CI | [`golden/fixture_expected.json`](golden/fixture_expected.json) |

GitHub Actions: [`.github/workflows/simulation-gate.yml`](../.github/workflows/simulation-gate.yml).

## Mocked vs production

- **CPU only** — not Neo device runtime or ARM edge.
- **Images mode** uses a small fixed dataset (not production camera feeds); still exercises JPEG decode, resize, and forward pass on real tensors.
- **Greengrass / YOLO** path is separate from this gate.

## Local — fixture self-test (synthetic)

```bash
cd simulation
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python fixtures/generate_fixture_model.py
python run_gate.py --model fixtures/minimal_model.pt --input-mode synthetic \
  --golden golden/fixture_expected.json --rtol 1e-3 --atol 1e-4
```

## Local — candidate validation (images, primary)

Use a real **`model.pt`** / **`model.pth`** or an archive (**`model.tar.gz`**, …) whose members include a TorchScript file (`.pt` / `.pth` preferred). If the gate still fails, it prints archive filenames — Neo-only `.so` / ONNX bundles are not loadable with `torch.jit.load`.

```bash
python run_gate.py --model "$HOME/Downloads/model.pt" --input-mode images --max-latency-ms 30000
# or an extracted training/Neo tarball:
python run_gate.py --model "$HOME/Downloads/model.tar.gz" --input-mode images --max-latency-ms 30000
```

With optional regression (baseline must be produced with the **same** `--images-dir` and model class):

```bash
python run_gate.py --model "$HOME/Downloads/model.pt" --input-mode images \
  --dump-golden > golden/my_baseline.json
python run_gate.py --model "$HOME/Downloads/model_next.pt" --input-mode images \
  --golden golden/my_baseline.json --rtol 1e-2
```

TinyConvNet + repo images baseline (for gate development):

```bash
python run_gate.py --model fixtures/minimal_model.pt --input-mode images \
  --golden golden/candidate_images_fixture.json --rtol 1e-3 --atol 1e-4
```

## CI

| Trigger | What runs |
| ------- | --------- |
| **Push / PR** | Generate fixture → **`--input-mode synthetic`** + `fixture_expected.json` |
| **workflow_dispatch** `artifact_url` | `curl` candidate → **`--input-mode images`** + `simulation/test_assets/images` (no golden; unknown model outputs) |

Manual run: **Actions → Simulation gate → Run workflow** → mode **`artifact_url`** → paste HTTPS URL (`.pt` / `.tar.gz` / `.tgz`) and optional **max_latency_ms**.

## Future: OTA promotion

Hook after Neo compile: download artifact, run this gate (images mode + stricter thresholds + optional golden), then allow deployment.
