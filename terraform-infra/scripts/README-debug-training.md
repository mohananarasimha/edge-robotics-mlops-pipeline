# Debug SageMaker training (`debug_sagemaker_training.py`)

Use this on the **training-stage** Terraform root (`module.storage` + `module.training_stage`) to run a minimal PyTorch training job **without TrafficCop**.

## Why the old boto3-only path failed (`exec train` / exit 127)

Hand-written `boto3.create_training_job` calls with `TrainingImage` + `HyperParameters` are **not** the same as SageMaker’s supported **framework script mode**. The PyTorch DLC uses `sagemaker-training-toolkit`: if the contract is wrong (or tarball layout/permissions are wrong), the launcher can treat the entry as a **shell command** named `train` instead of **`python train.py`**, which surfaces as **`[FATAL tini] exec train failed`** and **`AlgorithmError: exit code 127`**.

The **SageMaker Python SDK `PyTorch` Estimator** uploads `assets/train.py`, sets the right training image for `framework_version` / `py_version`, and submits a **`CreateTrainingJob`** that matches what the framework expects.

## One-time setup

```bash
cd terraform-infra
python3 -m venv .venv
source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r scripts/requirements-sagemaker-launcher.txt
```

Requires **Python 3.10+** (match the training image’s Python when possible).

## Terraform outputs and environment

After `terraform apply`:

```bash
cd terraform-infra
export AWS_REGION=us-east-1
export SAGEMAKER_ROLE_ARN="$(terraform output -raw sagemaker_execution_role_arn)"
export ARTIFACTS_BUCKET_NAME="$(terraform output -raw model_artifacts_bucket_name)"
export TELEMETRY_BUCKET_NAME="$(terraform output -raw telemetry_bucket_name)"
export SAGEMAKER_INSTANCE_TYPE=ml.m5.xlarge
export ENABLE_MANAGED_SPOT_TRAINING=false
export SAGEMAKER_MAX_RUNTIME_SECONDS=900
export SAGEMAKER_MAX_WAIT_SECONDS=1200
```

Optional: `TRAIN_CHANNEL_S3_URI` (default `s3://$TELEMETRY_BUCKET_NAME/telemetry/archive/`).

`SAGEMAKER_SUBMIT_S3_URI` is **only** used by `verify-tarball` (Terraform-built tarball). **`create-job`** uploads **`assets/train.py`** via the SDK to `code_location` under the artifacts bucket — it does **not** rely on that tarball for the training code.

## Commands

```bash
# Optional: confirm Terraform’s sourcedir.tar.gz still has root train.py
export SAGEMAKER_SUBMIT_S3_URI="$(terraform output -raw sagemaker_training_submit_s3_uri)"
python3 scripts/debug_sagemaker_training.py verify-tarball

# Print intended Estimator config (no job, no charge)
python3 scripts/debug_sagemaker_training.py create-job --print-json

# Start training (uses SageMaker SDK PyTorch Estimator; billable)
python3 scripts/debug_sagemaker_training.py create-job

# Verify tarball then start training
python3 scripts/debug_sagemaker_training.py verify-and-create

# Inspect a finished/failed job
python3 scripts/debug_sagemaker_training.py describe-job --job-name YOUR_JOB_NAME
```

## Aligning with `lambda_handler.py`

TrafficCop still uses **`boto3.create_training_job`** (single-file Lambda bundle). For a reliable script-mode launch from CI or Lambda, package the **`sagemaker`** library (or call a containerized submitter) and use the same **`PyTorch`** Estimator pattern as this script.
