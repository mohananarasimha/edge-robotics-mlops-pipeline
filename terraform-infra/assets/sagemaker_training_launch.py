"""
Shared SageMaker Python SDK launch (PyTorch Estimator, script mode).

Used by TrafficCop (Lambda) and scripts/debug_sagemaker_training.py.
"""

from __future__ import annotations

import os
from typing import Any

import boto3

try:
    from sagemaker.pytorch import PyTorch
    from sagemaker.session import Session
except ImportError:  # pragma: no cover
    PyTorch = None  # type: ignore[misc, assignment]
    Session = None  # type: ignore[misc, assignment]


def _env_bool(name: str, default: bool) -> bool:
    raw = os.environ.get(name)
    if raw is None or raw == "":
        return default
    return raw.strip().lower() in ("1", "true", "yes", "on")


def _env_int(name: str, default: int) -> int:
    raw = os.environ.get(name)
    if raw is None or raw == "":
        return default
    return int(raw)


def _env_str(name: str, default: str) -> str:
    raw = os.environ.get(name)
    if raw is None:
        return default
    stripped = raw.strip()
    if stripped == "":
        return default
    return stripped


_DEFAULT_INSTANCE_TYPE = "ml.m5.xlarge"
_DEFAULT_MAX_RUNTIME = 900
_DEFAULT_MAX_WAIT = 1200


def require_sagemaker_sdk() -> None:
    if PyTorch is None or Session is None:
        raise RuntimeError(
            "sagemaker SDK not importable; ensure Lambda layer or pip install sagemaker"
        )


def build_pytorch_estimator(*, source_dir: str, _job_name: str) -> Any:
    require_sagemaker_sdk()
    region = os.environ.get("AWS_REGION", "us-east-1")
    role_arn = os.environ.get("SAGEMAKER_ROLE_ARN", "").strip()
    if not role_arn:
        raise ValueError("SAGEMAKER_ROLE_ARN is required")
    artifacts_bucket = os.environ.get("ARTIFACTS_BUCKET_NAME") or os.environ.get("ARTIFACTS_BUCKET")
    if not artifacts_bucket:
        raise ValueError("ARTIFACTS_BUCKET_NAME (or ARTIFACTS_BUCKET) is required")

    output_path = f"s3://{artifacts_bucket}/sagemaker-output/"
    code_location = f"s3://{artifacts_bucket}/sagemaker-training/sdk-upload/"

    boto_sess = boto3.Session(region_name=region)
    sagemaker_session = Session(boto_session=boto_sess)

    instance_type = _env_str("SAGEMAKER_INSTANCE_TYPE", _DEFAULT_INSTANCE_TYPE)
    enable_spot = _env_bool("ENABLE_MANAGED_SPOT_TRAINING", True)
    max_run = _env_int("SAGEMAKER_MAX_RUNTIME_SECONDS", _DEFAULT_MAX_RUNTIME)
    max_wait = _env_int("SAGEMAKER_MAX_WAIT_SECONDS", _DEFAULT_MAX_WAIT)

    estimator_kwargs: dict[str, Any] = {
        "entry_point": "train.py",
        "source_dir": source_dir,
        "role": role_arn,
        "instance_count": 1,
        "instance_type": instance_type,
        "framework_version": "2.0.0",
        "py_version": "py310",
        "output_path": output_path,
        "code_location": code_location,
        "volume_size": 5,
        "max_run": max_run,
        "sagemaker_session": sagemaker_session,
        "environment": {"USE_SMDEBUG": "0"},
        "disable_profiler": True,
    }
    if enable_spot:
        estimator_kwargs["use_spot_instances"] = True
        estimator_kwargs["max_wait"] = max_wait
    else:
        estimator_kwargs["use_spot_instances"] = False

    return PyTorch(**estimator_kwargs)


def submit_pytorch_training_job(
    *,
    job_name: str,
    train_s3_uri: str,
    source_dir: str,
    wait: bool = False,
) -> str:
    estimator = build_pytorch_estimator(source_dir=source_dir, _job_name=job_name)
    estimator.fit(inputs={"train": train_s3_uri}, job_name=job_name, wait=wait, logs=wait)
    return job_name
