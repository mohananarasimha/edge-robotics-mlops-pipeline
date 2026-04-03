#!/usr/bin/env python3
"""Create small repo-managed JPEGs for candidate-mode image validation (run once; commit outputs)."""
from __future__ import annotations

from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
OUT = HERE / "images"


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    # Two distinct scenes (solid + gradient) so tensors differ per image.
    img0 = Image.new("RGB", (640, 480), color=(210, 105, 30))
    img0.save(OUT / "sample_01.jpg", quality=88)

    g = Image.new("RGB", (640, 480))
    px = g.load()
    assert px is not None
    for y in range(480):
        for x in range(640):
            px[x, y] = (x % 256, y % 256, (x + y) % 256)
    g.save(OUT / "sample_02.jpg", quality=88)
    print(f"Wrote {OUT / 'sample_01.jpg'} and {OUT / 'sample_02.jpg'}")


if __name__ == "__main__":
    main()
