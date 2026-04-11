"""
Stage 3: Start SageMaker Neo compilation when a training job completes.
Triggered by EventBridge (SageMaker Training Job State Change -> Completed).

Test mode: if event detail includes ModelArtifacts.S3ModelArtifacts (mock payload),
skip describe_training_job and use that URI directly.
"""
import json
import logging
import os
import re
import time

import boto3
from botocore.exceptions import ClientError

logger = logging.getLogger()
logger.setLevel(logging.INFO)

sm = boto3.client("sagemaker")

DEFAULT_DATA_INPUT = '{"images": [1, 3, 640, 640]}'


def _sanitize_compilation_job_name(training_job_name: str) -> str:
    """Neo compilation job name: letters, numbers, hyphens; max 63 chars."""
    base = re.sub(r"[^A-Za-z0-9-]", "-", training_job_name).strip("-")
    base = re.sub(r"-+", "-", base)[:32]
    suffix = str(int(time.time()))
    name = f"neo-{base}-{suffix}"
    return name[:63]


def _artifacts_bucket_name() -> str:
    """Model artifacts bucket from Terraform (never infer from training S3 URI)."""
    name = os.environ.get("ARTIFACTS_BUCKET_NAME")
    if not name:
        raise ValueError("ARTIFACTS_BUCKET_NAME environment variable is required")
    return name


def _neo_output_uri() -> str:
    """
    Neo compilation output prefix: key suffix from NEO_OUTPUT_S3_URI, bucket from
    ARTIFACTS_BUCKET_NAME only (environment consistency).
    """
    bucket = _artifacts_bucket_name()
    neo_out = os.environ.get("NEO_OUTPUT_S3_URI", "").rstrip("/")
    if neo_out.startswith("s3://"):
        without = neo_out.replace("s3://", "", 1)
        slash = without.find("/")
        suffix = without[slash + 1 :] if slash != -1 else "sagemaker-output/neo-compiled/jobs"
    else:
        suffix = "sagemaker-output/neo-compiled/jobs"
    return f"s3://{bucket}/{suffix}/"


def _compilation_role_arn() -> str:
    """Role passed to CreateCompilationJob (Neo compilation role from Terraform)."""
    role = os.environ.get("NEO_COMPILATION_ROLE_ARN") or os.environ.get("SAGEMAKER_ROLE_ARN")
    if not role:
        raise ValueError("Set NEO_COMPILATION_ROLE_ARN (or SAGEMAKER_ROLE_ARN for tests)")
    return role


def lambda_handler(event, context):
    logger.info("Received event: %s", json.dumps(event, default=str))

    try:
        _artifacts_bucket_name()
    except ValueError as exc:
        logger.error("%s", exc)
        return {"statusCode": 500, "body": json.dumps({"error": str(exc)})}

    detail = event.get("detail") or {}
    training_job_name = detail.get("TrainingJobName")

    model_artifacts = detail.get("ModelArtifacts") or {}
    injected_uri = model_artifacts.get("S3ModelArtifacts")

    if injected_uri:
        model_uri = injected_uri
        training_job_name = training_job_name or f"mock-job-{int(time.time())}"
        logger.info("Test mode: using ModelArtifacts.S3ModelArtifacts from event: %s", model_uri)
    else:
        status = detail.get("TrainingJobStatus")
        training_job_name = detail.get("TrainingJobName")
        if status != "Completed" or not training_job_name:
            logger.info("Skip: production path requires Completed status and TrainingJobName")
            return {"statusCode": 200, "body": json.dumps("ignored")}

        try:
            job_desc = sm.describe_training_job(TrainingJobName=training_job_name)
        except Exception as exc:
            logger.exception("describe_training_job failed for %s", training_job_name)
            return {"statusCode": 500, "body": json.dumps({"error": str(exc)})}

        model_uri = (job_desc.get("ModelArtifacts") or {}).get("S3ModelArtifacts")
        if not model_uri:
            logger.error("No ModelArtifacts.S3ModelArtifacts on training job %s", training_job_name)
            return {"statusCode": 400, "body": json.dumps("missing model artifacts")}

        logger.info("Production mode: model URI from describe_training_job: %s", model_uri)

    neo_output_uri = _neo_output_uri()
    logger.info("Neo output location (bucket from ARTIFACTS_BUCKET_NAME): %s", neo_output_uri)

    compilation_role_arn = _compilation_role_arn()
    data_input_config = os.environ.get("NEO_DATA_INPUT_CONFIG", DEFAULT_DATA_INPUT)
    # Neo CreateCompilationJob with TargetPlatform LINUX/ARM64 accepts PyTorch 1.7 or 1.8 only.
    framework_version = os.environ.get("NEO_PYTORCH_FRAMEWORK_VERSION", "1.8")
    max_runtime = int(os.environ.get("NEO_COMPILATION_MAX_RUNTIME_SECONDS", "3600"))

    compilation_job_name = _sanitize_compilation_job_name(training_job_name)

    try:
        response = sm.create_compilation_job(
            CompilationJobName=compilation_job_name,
            RoleArn=compilation_role_arn,
            InputConfig={
                "S3Uri": model_uri,
                "DataInputConfig": data_input_config,
                "Framework": "PYTORCH",
                "FrameworkVersion": framework_version,
            },
            OutputConfig={
                "S3OutputLocation": neo_output_uri,
                "TargetPlatform": {"Os": "LINUX", "Arch": "ARM64"},
            },
            StoppingCondition={"MaxRuntimeInSeconds": max_runtime},
        )
        arn = response.get("CompilationJobArn", "")
        logger.info("Started Neo compilation job %s: %s", compilation_job_name, arn)
    except ClientError as exc:
        code = exc.response.get("Error", {}).get("Code", "")
        if code == "ValidationException" and "CompilationJobName" in str(exc):
            logger.warning("Compilation job name conflict: %s", compilation_job_name)
            return {"statusCode": 200, "body": json.dumps("duplicate skipped")}
        logger.exception("create_compilation_job failed")
        return {"statusCode": 500, "body": json.dumps({"error": str(exc)})}

    return {
        "statusCode": 200,
        "body": json.dumps(
            {
                "compilation_job_name": compilation_job_name,
                "training_job_name": training_job_name,
                "compilation_job_arn": response.get("CompilationJobArn"),
                "input": model_uri,
                "output_prefix": neo_output_uri,
            }
        ),
    }
