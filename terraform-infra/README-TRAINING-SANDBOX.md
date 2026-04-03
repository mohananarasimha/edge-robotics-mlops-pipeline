# Training-stage sandbox (this branch)

Isolate **SageMaker training** debugging: S3 buckets, SageMaker execution role, and a Terraform-built **`train.py`** tarball. No Greengrass, Neo, OTA, EC2, TrafficCop Lambda, or IoT.

## Apply

```bash
cd terraform-infra
terraform init
terraform apply
```

Defaults: **`enable_baseline_yolov8_upload=false`** so apply works without a local `model.tar.gz`. Enable the baseline upload in [`variables.tf`](variables.tf) if you need a seeded object.

## Outputs (for the debug launcher)

```bash
terraform output -raw sagemaker_execution_role_arn
terraform output -raw sagemaker_training_submit_s3_uri
terraform output -raw telemetry_bucket_name
terraform output -raw model_artifacts_bucket_name
```

## Run the debug training launcher

From `terraform-infra/` (Python 3.10+, `boto3`):

```bash
export AWS_REGION=us-east-1
export SAGEMAKER_ROLE_ARN="$(terraform output -raw sagemaker_execution_role_arn)"
export ARTIFACTS_BUCKET_NAME="$(terraform output -raw model_artifacts_bucket_name)"
export TELEMETRY_BUCKET_NAME="$(terraform output -raw telemetry_bucket_name)"
export SAGEMAKER_SUBMIT_S3_URI="$(terraform output -raw sagemaker_training_submit_s3_uri)"
export ENABLE_MANAGED_SPOT_TRAINING=false
export SAGEMAKER_MAX_RUNTIME_SECONDS=900
export SAGEMAKER_MAX_WAIT_SECONDS=1200

python3 scripts/debug_sagemaker_training.py verify-tarball
python3 scripts/debug_sagemaker_training.py create-job
```

See [`scripts/README-debug-training.md`](scripts/README-debug-training.md) for flags (`--print-json`, local tarball check).

## Inspect success / failure

- **Console:** SageMaker → Training → Jobs → select job → logs / failure reason.
- **CLI:**
  ```bash
  aws sagemaker describe-training-job --training-job-name <name>
  aws logs tail /aws/sagemaker/TrainingJobs --follow   # if log group exists for the job
  ```
- **Common failures:** `exec train failed` / **127** → do not set **`SAGEMAKER_PROGRAM=train`** (use **`train.py`** or rely on **`build_create_training_job_params`** normalization in **`lambda_handler.py`**); bad tarball; IAM / PassRole.

## Destroy

```bash
cd terraform-infra
terraform destroy
```

Buckets use **`force_destroy = true`** in [`modules/storage`](modules/storage) for easier teardown during iteration.

## Porting fixes back to `main`

1. Keep changes to **[`assets/train.py`](assets/train.py)** and any **packaging** rules (archive root = `train.py`).
2. Merge **`modules/training_stage`** logic into **`modules/sagemaker_lambda`** on main: same IAM + **`archive_file`** + **`aws_s3_object`** + Lambda env **`SAGEMAKER_SUBMIT_S3_URI`** (TrafficCop).
3. Restore full **`main.tf`** module graph (network, `sagemaker_lambda`, `sagemaker_neo`, `greengrass`, `compute`, `phase3_ota`, etc.), **`greengrass_deployment.tf`**, **`providers.tf`** (`awscc` if Greengrass), and root **`variables.tf`** / **`outputs.tf`** from main.
4. Re-add **`terraform apply`** for the full stack; validate TrafficCop and **`scripts/debug_sagemaker_training.py`** still agree on `CreateTrainingJob` params (shared pattern: [`assets/lambda_handler.py`](assets/lambda_handler.py)).
