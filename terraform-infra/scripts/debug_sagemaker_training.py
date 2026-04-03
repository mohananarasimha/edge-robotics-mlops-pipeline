
#!/usr/bin/env python3
"""
Debug SageMaker training without TrafficCop. See scripts/README-debug-training.md.

Uses the shared SageMaker Python SDK path in assets/sagemaker_training_launch.py.
"""

from __future__ import annotations

import argparse
import io
import json
import os
import sys
import tarfile
import time
from pathlib import Path
from typing import Any, Sequence
from urllib.parse import urlparse

import boto3

_TI = Path(__file__).resolve().parent.parent / "assets"
if str(_TI) not in sys.path:
    sys.path.insert(0, str(_TI))

from sagemaker_training_launch import (  # noqa: E402
    require_sagemaker_sdk,
    submit_pytorch_training_job,
)


def _terraform_infra_dir() -> Path:
    return Path(__file__).resolve().parent.parent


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


def _parse_s3_uri(uri: str) -> tuple[str, str]:
    p = urlparse(uri)
    if p.scheme != "s3" or not p.netloc:
        raise ValueError(f"Not a valid s3 URI: {uri}")
    key = p.path.lstrip("/")
    if not key:
        raise ValueError(f"S3 URI missing key: {uri}")
    return p.netloc, key


def verify_tarball_bytes(label: str, data: bytes) -> None:
    """Ensure a root-level train.py exists in the gzip tar (SageMaker script mode)."""
    bio = io.BytesIO(data)
    with tarfile.open(fileobj=bio, mode="r:gz") as tf:
        names = [m.name for m in tf.getmembers() if m.isfile()]

    root_files = set()
    for n in names:
        norm = n.lstrip("./")
        if "/" not in norm:
            root_files.add(norm)
    if "train.py" not in root_files:
        raise ValueError(
            f"{label}: need root-level train.py in tar.gz. File members: {names!r}"
        )
    print(f"{label}: OK — root-level train.py present. Members: {names}")


def verify_local_tarball(path: Path) -> None:
    verify_tarball_bytes(str(path), path.read_bytes())


def verify_s3_tarball(uri: str) -> None:
    bucket, key = _parse_s3_uri(uri)
    s3 = boto3.client("s3")
    print(f"Downloading s3://{bucket}/{key} ...")
    obj = s3.get_object(Bucket=bucket, Key=key)
    verify_tarball_bytes(f"s3://{bucket}/{key}", obj["Body"].read())


def _assets_dir() -> Path:
    return _terraform_infra_dir() / "assets"


def _estimator_launch_summary(job_name: str) -> dict[str, Any]:
    region = os.environ.get("AWS_REGION", "us-east-1")
    role_arn = os.environ.get("SAGEMAKER_ROLE_ARN", "").strip()
    artifacts = os.environ.get("ARTIFACTS_BUCKET_NAME") or os.environ.get("ARTIFACTS_BUCKET") or ""
    telemetry = os.environ.get("TELEMETRY_BUCKET_NAME", "").strip()
    train_uri = os.environ.get("TRAIN_CHANNEL_S3_URI", "").strip() or (
        f"s3://{telemetry}/telemetry/archive/" if telemetry else ""
    )
    return {
        "mechanism": "sagemaker.pytorch.PyTorch Estimator (script mode) via sagemaker_training_launch",
        "job_name": job_name,
        "entry_point": "train.py",
        "source_dir": str(_assets_dir()),
        "role": role_arn,
        "framework_version": "2.0.0",
        "py_version": "py310",
        "instance_type": _env_str("SAGEMAKER_INSTANCE_TYPE", _DEFAULT_INSTANCE_TYPE),
        "train_channel": train_uri,
        "output_path": f"s3://{artifacts}/sagemaker-output/" if artifacts else "",
        "code_location": f"s3://{artifacts}/sagemaker-training/sdk-upload/" if artifacts else "",
        "use_spot_instances": _env_bool("ENABLE_MANAGED_SPOT_TRAINING", True),
        "max_run": _env_int("SAGEMAKER_MAX_RUNTIME_SECONDS", _DEFAULT_MAX_RUNTIME),
        "max_wait": _env_int("SAGEMAKER_MAX_WAIT_SECONDS", _DEFAULT_MAX_WAIT),
    }


def cmd_create_job(args: argparse.Namespace) -> int:
    try:
        require_sagemaker_sdk()
    except RuntimeError as e:
        print(str(e), file=sys.stderr)
        print("Install: pip install -r scripts/requirements-sagemaker-launcher.txt", file=sys.stderr)
        return 2

    job_name = args.job_name or f"debug-train-{int(time.time())}"
    if args.print_json:
        print(json.dumps(_estimator_launch_summary(job_name), indent=2, default=str))
        return 0

    train_s3_uri = os.environ.get("TRAIN_CHANNEL_S3_URI", "").strip()
    if not train_s3_uri:
        tb = os.environ.get("TELEMETRY_BUCKET_NAME", "").strip()
        if not tb:
            print("Set TELEMETRY_BUCKET_NAME or TRAIN_CHANNEL_S3_URI", file=sys.stderr)
            return 2
        train_s3_uri = f"s3://{tb}/telemetry/archive/"

    assets = _assets_dir()
    if not (assets / "train.py").is_file():
        print(f"Missing {assets / 'train.py'}", file=sys.stderr)
        return 2

    print(f"Submitting PyTorch Estimator TrainingJobName={job_name} ...")
    submit_pytorch_training_job(
        job_name=job_name,
        train_s3_uri=train_s3_uri,
        source_dir=str(assets),
        wait=True,
    )
    print(f"Finished: {job_name}")
    return 0


def cmd_verify_tarball(args: argparse.Namespace) -> int:
    if getattr(args, "local", None):
        verify_local_tarball(Path(args.local).expanduser().resolve())
        return 0
    uri = getattr(args, "submit_uri", None) or os.environ.get("SAGEMAKER_SUBMIT_S3_URI", "").strip()
    if not uri:
        print("Set SAGEMAKER_SUBMIT_S3_URI or use --local PATH", file=sys.stderr)
        return 2
    verify_s3_tarball(uri)
    return 0


def cmd_describe_job(args: argparse.Namespace) -> int:
    name = (args.job_name or "").strip()
    if not name:
        print("--job-name is required", file=sys.stderr)
        return 2
    sm = boto3.client("sagemaker", region_name=os.environ.get("AWS_REGION", "us-east-1"))
    resp = sm.describe_training_job(TrainingJobName=name)
    out = {
        "TrainingJobName": resp.get("TrainingJobName"),
        "TrainingJobStatus": resp.get("TrainingJobStatus"),
        "SecondaryStatus": resp.get("SecondaryStatus"),
        "FailureReason": resp.get("FailureReason"),
        "HyperParameters": resp.get("HyperParameters"),
        "Environment": resp.get("Environment"),
        "AlgorithmSpecification": {
            "TrainingImage": resp.get("AlgorithmSpecification", {}).get("TrainingImage"),
        },
    }
    print(json.dumps(out, indent=2, default=str))
    return 0


def cmd_verify_and_create(args: argparse.Namespace) -> int:
    assets = _assets_dir() / "train.py"
    if not assets.is_file():
        print(f"Missing {assets}", file=sys.stderr)
        return 2
    vargs = argparse.Namespace(
        local=getattr(args, "local", None),
        submit_uri=getattr(args, "submit_uri", None),
    )
    rc = cmd_verify_tarball(vargs)
    if rc != 0:
        return rc
    return cmd_create_job(
        argparse.Namespace(
            job_name=getattr(args, "job_name", None),
            print_json=False,
        )
    )


def main(argv: Sequence[str] | None = None) -> int:
    p = argparse.ArgumentParser(description="Debug SageMaker training (SDK shared with TrafficCop).")
    sub = p.add_subparsers(dest="cmd", required=True)

    v = sub.add_parser("verify-tarball", help="Check tar.gz has root train.py.")
    v.add_argument("--local", metavar="PATH", help="Local tar.gz path")
    v.add_argument("--submit-uri", dest="submit_uri", help="S3 URI (default: env SAGEMAKER_SUBMIT_S3_URI)")
    v.set_defaults(func=cmd_verify_tarball)

    c = sub.add_parser("create-job", help="PyTorch Estimator.fit() via sagemaker_training_launch.")
    c.add_argument("--job-name", dest="job_name", help="Default: debug-train-<unix>")
    c.add_argument("--print-json", action="store_true", help="Print launch summary only.")
    c.set_defaults(func=cmd_create_job)

    a = sub.add_parser("verify-and-create", help="verify-tarball then create-job")
    a.add_argument("--local", metavar="PATH")
    a.add_argument("--submit-uri")
    a.add_argument("--job-name", dest="job_name")
    a.set_defaults(func=cmd_verify_and_create)

    d = sub.add_parser("describe-job", help="DescribeTrainingJob HyperParameters + Environment.")
    d.add_argument("--job-name", dest="job_name", required=True)
    d.set_defaults(func=cmd_describe_job)

    ns = p.parse_args(list(argv) if argv is not None else None)
    return int(ns.func(ns))


if __name__ == "__main__":
    raise SystemExit(main())
