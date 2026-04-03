#!/usr/bin/env python3
"""
SageMaker PyTorch training entrypoint (training-sandbox branch).

Minimal job that completes and writes TorchScript under SM_MODEL_DIR for pipeline validation.

HyperParameters.sagemaker_program must be the script filename (e.g. train.py). A bare
`train` can make the DLC exec `train` as a binary (tini: exec train failed). See
lambda_handler._normalize_sagemaker_program.
"""

from __future__ import annotations

import logging
import os
from pathlib import Path

import torch
import torch.nn as nn

logger = logging.getLogger(__name__)
logging.basicConfig(level=logging.INFO)


class TinyConvNet(nn.Module):
    def __init__(self, num_classes: int = 4) -> None:
        super().__init__()
        self.net = nn.Sequential(
            nn.Conv2d(3, 16, kernel_size=3, stride=2, padding=1),
            nn.ReLU(inplace=True),
            nn.Conv2d(16, 16, kernel_size=3, stride=2, padding=1),
            nn.ReLU(inplace=True),
            nn.AdaptiveAvgPool2d((1, 1)),
        )
        self.fc = nn.Linear(16, num_classes)

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        x = self.net(x)
        x = x.flatten(1)
        return self.fc(x)


def _device() -> torch.device:
    return torch.device("cuda" if torch.cuda.is_available() else "cpu")


def main() -> None:
    model_dir = Path(os.environ["SM_MODEL_DIR"])
    train_root = Path(os.environ.get("SM_CHANNEL_TRAIN", "/opt/ml/input/data/train"))
    model_dir.mkdir(parents=True, exist_ok=True)

    logger.info("SM_CHANNEL_TRAIN=%s SM_MODEL_DIR=%s", train_root, model_dir)

    device = _device()
    model = TinyConvNet().to(device)
    example = torch.randn(1, 3, 640, 640, device=device)
    target = torch.randn(1, 4, device=device)

    model.train()
    optimizer = torch.optim.SGD(model.parameters(), lr=0.01)
    loss_fn = nn.MSELoss()
    optimizer.zero_grad()
    outputs = model(example)
    loss: torch.Tensor = loss_fn(outputs, target)
    loss.backward()
    optimizer.step()
    logger.info("placeholder train loss=%s", float(loss))

    model.eval()
    cpu_ex = example.detach().cpu()
    traced = torch.jit.trace(model.cpu(), cpu_ex)
    out_file = model_dir / "model.pt"
    traced.save(str(out_file))
    logger.info("wrote TorchScript: %s", out_file)


if __name__ == "__main__":
    main()
