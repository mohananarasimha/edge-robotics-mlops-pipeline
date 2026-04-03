# Full pipeline wiring (restored root)

## Modules wired (root `main.tf`)

| Module | Role |
|--------|------|
| `network` | VPC, public subnet, edge security group |
| `storage` | Telemetry + model artifacts S3 buckets |
| `telemetry_iot` | DynamoDB `RobotTelemetry`, IoT rule `telemetry/fleet` |
| `iam_edge` | EC2 / Greengrass edge instance profile and policies |
| `greengrass` | Component versions (Flywheel, VisionSystem, AiModel baseline artifact), thing group `simulated-fleet`; fleet deploy targets Flywheel + VisionSystem only (AiModel OTA-owned) |
| Root `greengrass_deployment.tf` | Fleet **`awscc_greengrassv2_deployment`** targeting that group (Terraform owns deployment; user-data only provisions + joins the thing) |
| `sagemaker_lambda` | TrafficCop Lambda (**container image** on ECR; SageMaker SDK too large for layer zip), train.py tarball |
| `sagemaker_neo` | Neo compiler Lambda + EventBridge on training `Completed` |
| `phase3_ota` | OTA deployer Lambda + Greengrass account service role association |
| `compute` | ARM64 edge EC2 + user data |

The previous sandbox-only `module.training_stage` is **not** used in the root graph; training
artifacts and the single `sagemaker_execution_role` live in `module.sagemaker_lambda`.

**Simulation gate (CI, not Terraform):** repo root [`simulation/`](../simulation/) validates TorchScript load + inference + latency + golden regression (fixture model). Intended to evolve into a **promotion check** before OTA; see [`simulation/README.md`](../simulation/README.md).

## TrafficCop → training

1. S3 `ObjectCreated` under `telemetry/inbox/` on the **telemetry** bucket invokes **TrafficCop**.
2. Lambda archives objects to `telemetry/archive/` when the inbox batch threshold is met.
3. **Primary path:** SageMaker Python SDK `submit_pytorch_training_job()` from
   `assets/sagemaker_training_launch.py` (PyTorch Estimator, `wait=False` in Lambda). Dependencies
   ship inside the **TrafficCop Docker image** (see `modules/sagemaker_lambda/Dockerfile`); the old
   zip+layer approach hit AWS **PublishLayerVersion** size limits (~70MB).
4. **Fallback:** `boto3.create_training_job` with normalized script-mode hyperparameters if
   `USE_SAGEMAKER_SDK=false` or SDK submit raises.

Environment includes `SAGEMAKER_SUBMIT_S3_URI` pointing at the Terraform-uploaded `train.py`
tarball (`sagemaker-training/source/sourcedir.tar.gz`).

## `module.sagemaker_lambda` inputs

- `assets_dir`, `lambda_build_dir`
- `telemetry_bucket_arn`, `telemetry_bucket_id`
- `model_artifacts_bucket_arn`, `model_artifacts_bucket_id`

## What to test first after `terraform apply`

1. `terraform output` — confirm bucket names and ARNs.
2. **TrafficCop path:** upload enough objects under `telemetry/inbox/` (default threshold 10) **or**
   run `scripts/debug_sagemaker_training.py create-job` with `SAGEMAKER_ROLE_ARN`,
   `ARTIFACTS_BUCKET_NAME`, `TELEMETRY_BUCKET_NAME` set from outputs.
3. End-to-end edge / OTA last (Greengrass TES role and core prerequisites).

See [GREENGRASS_DEPLOYMENT.md](./GREENGRASS_DEPLOYMENT.md) for the Terraform vs user-data split and verification commands.

## Assumptions

- `GreengrassV2TokenExchangeRole` may need to exist before some IAM attachments succeed (created by
  Greengrass on the device).
- `phase3_ota` uses `local-exec` and requires AWS CLI v2 credentials.
- First `terraform apply` runs **Docker** (`docker build` / `docker push`) for the TrafficCop image
  (network for base image + PyPI). Requires Docker and AWS CLI; see `modules/sagemaker_lambda/README.md`.
