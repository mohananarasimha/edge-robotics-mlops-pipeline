# Real-image validation set

JPEGs under [`images/`](images/) are used when `run_gate.py` is run with **`--input-mode images`** (primary **candidate** validation path). Images are 640×480 RGB; the gate resizes to **640×640** before inference.

To regenerate (e.g. after changing `build_images.py`):

```bash
cd simulation && source .venv/bin/activate
pip install -r requirements.txt
python test_assets/build_images.py
```

Then refresh optional goldens if you use them:

```bash
python run_gate.py --model fixtures/minimal_model.pt --input-mode images --dump-golden > golden/candidate_images_fixture.json
```
