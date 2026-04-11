"""
Simulation gate: neo-compiled/jobs/*.tar.gz -> validate -> copy to neo-approved/ or write marker under neo-simulation-failed/.

OTA is triggered only by S3 notifications on neo-approved/ (ota_deployer), not by this Lambda.
"""
from __future__ import annotations

import json
import logging
import os
import re
import tarfile
import time
import urllib.parse
from pathlib import Path

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

_s3 = boto3.client("s3")

# Neo ARM64 compilation bundles often contain .so, extensionless payloads, params/graph JSON — not TorchScript .pt trees.
_DOCISH_NAME = re.compile(
    r"(^|/)(readme|license|changelog|copying|notice)(\.|$)|\.(md|txt|rst)$",
    re.IGNORECASE,
)
_NEO_LIKE_SUBSTR = (
    "neo",
    "compiled",
    "linux_arm64",
    "linux-arm64",
    "arm64",
    "model",
    "params",
    "graph",
    "symbol",
    "sagemaker",
)
_BINARY_EXT = frozenset(
    {
        ".so",
        ".pt",
        ".pth",
        ".jit",
        ".onnx",
        ".bin",
        ".pb",
        ".params",
        ".json",
        ".gz",
        ".tar",
        ".dylib",
    }
)


def _require_env(name: str) -> str:
    v = os.environ.get(name)
    if not v:
        raise ValueError(f"Missing required environment variable: {name}")
    return v


def _normalize_prefix(p: str) -> str:
    p = p.strip()
    if not p.endswith("/"):
        return p + "/"
    return p


def _plausible_neo_payload_member(name: str, size: int) -> bool:
    """True if this member could be part of a SageMaker Neo compiled artifact (not TorchScript-specific)."""
    if size <= 0:
        return False
    n = name.lower()
    if any(s in n for s in _NEO_LIKE_SUBSTR):
        return True
    ext = Path(name).suffix.lower()
    if ext in _BINARY_EXT:
        return True
    # Extensionless blobs are common in Neo output (e.g. model-LINUX_ARM64).
    if ext == "" and size >= 64:
        return True
    # Any sufficiently large member is treated as compiled payload.
    if size >= 512:
        return True
    return False


def validate_neo_compiled_tarball(path: Path) -> None:
    if not path.is_file() or path.stat().st_size == 0:
        raise ValueError("artifact missing or empty")

    with tarfile.open(path, mode="r:*") as tf:
        members = [m for m in tf.getmembers() if m.isfile()]
        if not members:
            raise ValueError("archive contains no regular files")

        for m in members:
            logger.info("archive member: name=%r size=%s", m.name, m.size)

        nonempty = [m for m in members if m.size and m.size > 0]
        if not nonempty:
            raise ValueError("archive has no non-empty regular files")

        # Reject documentation-only archives (no binary payload).
        if all(_DOCISH_NAME.search(m.name) for m in nonempty) and max(m.size for m in nonempty) < 256:
            names = [m.name for m in nonempty]
            raise ValueError(f"archive looks documentation-only (members={names!r})")

        plausible = [m for m in nonempty if _plausible_neo_payload_member(m.name, m.size)]
        if not plausible:
            names_sizes = [(m.name, m.size) for m in nonempty]
            raise ValueError(
                "no plausible Neo compiled payload (expected .so / params / graphs / extensionless blobs / large files); "
                f"nonempty members were: {names_sizes!r}"
            )

        logger.info(
            "Simulation gate PASS: plausible Neo payload member(s): %s",
            [m.name for m in plausible[:25]],
        )


def _approved_dest_key(*, source_key: str, jobs_prefix: str, approved_prefix: str) -> str:
    jobs_prefix = _normalize_prefix(jobs_prefix)
    approved_prefix = _normalize_prefix(approved_prefix)
    if not source_key.startswith(jobs_prefix):
        raise ValueError("source key not under jobs prefix")
    relative = source_key[len(jobs_prefix) :]
    return f"{approved_prefix}{relative}"


def _failure_marker_key(*, failed_prefix: str, source_key: str) -> str:
    failed_prefix = _normalize_prefix(failed_prefix)
    safe = source_key.replace("/", "_")[:220]
    return f"{failed_prefix}{int(time.time())}_{safe}.json"


def lambda_handler(event, context):
    bucket_expect = _require_env("ARTIFACTS_BUCKET_NAME")
    jobs_prefix = _normalize_prefix(_require_env("NEO_SIMULATION_JOBS_PREFIX"))
    approved_prefix = _normalize_prefix(_require_env("NEO_APPROVED_PREFIX"))
    failed_prefix = _normalize_prefix(_require_env("NEO_SIMULATION_FAILED_PREFIX"))

    try:
        record = event["Records"][0]
        bucket = record["s3"]["bucket"]["name"]
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"], encoding="utf-8")
    except (KeyError, IndexError, TypeError) as exc:
        logger.error("Invalid S3 event: %s", exc)
        return {"statusCode": 400, "body": json.dumps("Invalid S3 event")}

    if bucket != bucket_expect:
        logger.error("Bucket mismatch: got %r expected %r", bucket, bucket_expect)
        return {"statusCode": 400, "body": json.dumps("wrong bucket")}

    if not key.startswith(jobs_prefix) or not key.endswith(".tar.gz"):
        logger.info("Skipping (not a Neo jobs .tar.gz under %s): %s", jobs_prefix, key)
        return {"statusCode": 200, "body": json.dumps("ignored")}

    local = Path("/tmp") / "simulation_gate_input.tar.gz"
    logger.info("Downloading s3://%s/%s -> %s", bucket, key, local)
    _s3.download_file(bucket, key, str(local))

    try:
        validate_neo_compiled_tarball(local)
    except (OSError, ValueError, tarfile.TarError) as exc:
        logger.error("Simulation gate failed: %s", exc)
        marker_key = _failure_marker_key(failed_prefix=failed_prefix, source_key=key)
        body = {
            "bucket": bucket,
            "source_key": key,
            "error": str(exc),
            "phase": "simulation_gate",
        }
        _s3.put_object(
            Bucket=bucket,
            Key=marker_key,
            Body=json.dumps(body, indent=2).encode("utf-8"),
            ContentType="application/json",
        )
        logger.info("Wrote failure marker s3://%s/%s", bucket, marker_key)
        return {"statusCode": 422, "body": json.dumps({"ok": False, "error": str(exc), "marker": marker_key})}

    dest_key = _approved_dest_key(source_key=key, jobs_prefix=jobs_prefix, approved_prefix=approved_prefix)
    copy_source = {"Bucket": bucket, "Key": key}
    logger.info("Copying to s3://%s/%s", bucket, dest_key)
    _s3.copy_object(CopySource=copy_source, Bucket=bucket, Key=dest_key)

    return {"statusCode": 200, "body": json.dumps({"ok": True, "source": key, "approved_key": dest_key})}
