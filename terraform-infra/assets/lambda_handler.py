"""
TrafficCop Lambda: archive inbox telemetry, then start SageMaker training.

Primary path: SageMaker Python SDK (PyTorch Estimator) via sagemaker_training_launch.py
and a Lambda layer (see modules/sagemaker_lambda). Fallback: boto3 CreateTrainingJob with
normalized script-mode hyperparameters.
"""
import json
import os
import time
import boto3

_DLC_ACCOUNT = "763104351884"
INBOX_PREFIX = "telemetry/inbox/"
ARCHIVE_PREFIX = "telemetry/archive/"
MIN_INBOX_OBJECTS = 10

_DEFAULT_INSTANCE_TYPE = "ml.m5.xlarge"
_DEFAULT_MAX_RUNTIME = 900
_DEFAULT_MAX_WAIT = 1200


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


def _normalize_sagemaker_program(name: str) -> str:
    n = str(name).strip()
    if not n:
        out = "train.py"
    elif not n.endswith(".py"):
        out = f"{n}.py"
    else:
        out = n
    return out


def build_create_training_job_params(
    *,
    job_name: str,
    role_arn: str,
    training_image: str,
    train_s3_uri: str,
    output_path: str,
    instance_type: str,
    enable_managed_spot_training: bool,
    max_runtime_seconds: int,
    max_wait_seconds: int,
    hyperparameters: dict[str, str],
) -> dict:
    stopping = {"MaxRuntimeInSeconds": max_runtime_seconds}
    hp: dict[str, str] = {k: str(v).strip() for k, v in hyperparameters.items()}
    _incoming_prog = hp.get("sagemaker_program", "train.py")
    hp["sagemaker_job_name"] = job_name
    hp["sagemaker_program"] = _normalize_sagemaker_program(_incoming_prog)
    hp["default_user_module_name"] = hp["sagemaker_program"]

    params = {
        "TrainingJobName": job_name,
        "RoleArn": role_arn,
        "AlgorithmSpecification": {
            "TrainingImage": training_image,
            "TrainingInputMode": "File",
        },
        "HyperParameters": hp,
        "Environment": {
            "USE_SMDEBUG": "0",
            "SAGEMAKER_PROGRAM": hp["sagemaker_program"],
        },
        "InputDataConfig": [
            {
                "ChannelName": "train",
                "DataSource": {
                    "S3DataSource": {
                        "S3DataType": "S3Prefix",
                        "S3Uri": train_s3_uri,
                        "S3DataDistributionType": "FullyReplicated",
                    }
                },
            }
        ],
        "OutputDataConfig": {"S3OutputPath": output_path},
        "ResourceConfig": {
            "InstanceType": instance_type,
            "InstanceCount": 1,
            "VolumeSizeInGB": 5,
        },
        "StoppingCondition": stopping,
    }
    if enable_managed_spot_training:
        stopping["MaxWaitTimeInSeconds"] = max_wait_seconds
        params["EnableManagedSpotTraining"] = True
    return params


def _list_inbox_objects(s3_client, bucket: str) -> list:
    paginator = s3_client.get_paginator("list_objects_v2")
    out = []
    for page in paginator.paginate(Bucket=bucket, Prefix=INBOX_PREFIX):
        for obj in page.get("Contents", []):
            key = obj["Key"]
            if key == INBOX_PREFIX or key.endswith("/"):
                continue
            out.append(obj)
    return out


def lambda_handler(event, context):
    print("Received event: " + json.dumps(event, indent=2))

    s3 = boto3.client("s3")
    sm = boto3.client("sagemaker")

    record = event["Records"][0]
    bucket = record["s3"]["bucket"]["name"]

    role_arn = os.environ.get("SAGEMAKER_ROLE_ARN")
    artifacts_bucket = os.environ.get("ARTIFACTS_BUCKET_NAME") or os.environ.get("ARTIFACTS_BUCKET")
    if not role_arn:
        raise ValueError("SAGEMAKER_ROLE_ARN environment variable is required")
    if not artifacts_bucket:
        raise ValueError("ARTIFACTS_BUCKET_NAME environment variable is required")

    submit_uri = os.environ.get("SAGEMAKER_SUBMIT_S3_URI", "").strip()
    if not submit_uri:
        raise ValueError(
            "SAGEMAKER_SUBMIT_S3_URI is required (Terraform uploads train.py bundle; see modules/sagemaker_lambda)"
        )

    objects = _list_inbox_objects(s3, bucket)
    count = len(objects)
    print(f"Current hard examples in inbox: {count}")

    if count < MIN_INBOX_OBJECTS:
        return {
            "statusCode": 200,
            "body": json.dumps(f"Waiting for batch. Current: {count}/{MIN_INBOX_OBJECTS}"),
        }

    print("Batch size reached! Moving files to archive FIRST...")

    try:
        for obj in objects:
            old_key = obj["Key"]
            new_key = old_key.replace(INBOX_PREFIX, ARCHIVE_PREFIX, 1)
            s3.copy_object(Bucket=bucket, CopySource={"Bucket": bucket, "Key": old_key}, Key=new_key)
            s3.delete_object(Bucket=bucket, Key=old_key)
        print("Inbox archived successfully. Now triggering SageMaker...")
    except Exception as exc:
        print(f"Failed to move files: {exc}")
        raise exc

    region = os.environ.get("AWS_REGION", "us-east-1")
    training_image = (
        f"{_DLC_ACCOUNT}.dkr.ecr.{region}.amazonaws.com/pytorch-training:2.0.0-cpu-py310-ubuntu20.04-ec2"
    )
    job_name = f"yolov8-finetune-{int(time.time())}"
    output_path = f"s3://{artifacts_bucket}/sagemaker-output/"
    train_s3_uri = f"s3://{bucket}/{ARCHIVE_PREFIX}"

    instance_type = _env_str("SAGEMAKER_INSTANCE_TYPE", _DEFAULT_INSTANCE_TYPE)
    enable_spot = _env_bool("ENABLE_MANAGED_SPOT_TRAINING", True)
    max_runtime = _env_int("SAGEMAKER_MAX_RUNTIME_SECONDS", _DEFAULT_MAX_RUNTIME)
    max_wait = _env_int("SAGEMAKER_MAX_WAIT_SECONDS", _DEFAULT_MAX_WAIT)
    aws_region = os.environ.get("AWS_REGION", "us-east-1")
    train_program = _env_str("SAGEMAKER_PROGRAM", "train.py")
    hyperparameters: dict[str, str] = {
        "sagemaker_program": train_program,
        "sagemaker_submit_directory": submit_uri,
        "sagemaker_region": aws_region,
    }

    use_sdk = _env_bool("USE_SAGEMAKER_SDK", True)
    source_dir = os.environ.get("LAMBDA_TASK_ROOT", "/var/task")

    if use_sdk:
        try:
            from sagemaker_training_launch import submit_pytorch_training_job

            submit_pytorch_training_job(
                job_name=job_name,
                train_s3_uri=train_s3_uri,
                source_dir=source_dir,
                wait=False,
            )
            print(f"Started training job (SageMaker SDK): {job_name}")
            return {
                "statusCode": 200,
                "body": json.dumps(f"Batch processed; training submitted via SDK: {job_name}"),
            }
        except Exception as exc:
            print(f"SageMaker SDK submit failed; falling back to boto3 CreateTrainingJob: {exc}")

    job_params = build_create_training_job_params(
        job_name=job_name,
        role_arn=role_arn,
        training_image=training_image,
        train_s3_uri=train_s3_uri,
        output_path=output_path,
        instance_type=instance_type,
        enable_managed_spot_training=enable_spot,
        max_runtime_seconds=max_runtime,
        max_wait_seconds=max_wait,
        hyperparameters=hyperparameters,
    )

    try:
        print(
            "CreateTrainingJob (fallback) fields: "
            + json.dumps(
                {
                    "sagemaker_program": job_params.get("HyperParameters", {}).get("sagemaker_program"),
                    "default_user_module_name": job_params.get("HyperParameters", {}).get(
                        "default_user_module_name"
                    ),
                }
            )
        )
        sm.create_training_job(**job_params)
        print(f"Started training job (boto3): {job_name}")
    except Exception as exc:
        print(f"SageMaker CreateTrainingJob failed: {exc}")
        return {"statusCode": 500, "body": json.dumps({"error": str(exc)})}

    return {"statusCode": 200, "body": json.dumps("Batch processed and training started!")}
