# Architecture state

Snapshot of the **declared baseline** and **named AWS / Greengrass resources** in this repository (from Terraform under `terraform-infra/` and Lambda sources). S3 bucket **suffixes** are random per environment; **`com.robot.VisionSystem`** uses `var.vision_system_version`; **baseline `com.robot.AiModel`** uses `var.ai_model_baseline_version` (default below).

---

## Tech stack baseline (strict)

| Layer | Requirement |
|-------|-------------|
| **Python** | **3.10+** for local tools / simulators; **`neo_compiler`** Lambda uses **python3.10**; **`TrafficCop`** / **`ota_deployer`** use **python3.11**; Greengrass component runtime uses **Python 3.11** venv on the edge (`/opt/robot_venv`). |
| **Boto3** | Used in **Lambda** sources under **`terraform-infra/assets/`** (`lambda_handler.py` → TrafficCop, `neo_compiler.py`, `ota_deployer.py`) and edge scripts **`edge_flywheel.py`**, **`robot_vision.py`** (same folder, uploaded by **`modules/greengrass`**). |
| **Terraform** | **>= 1.5.0** (`terraform-infra/versions.tf`). **Source files:** `terraform-infra/assets/` (user data template, Lambdas, Greengrass `.py` sources). **Generated Lambda packages:** `terraform-infra/build/lambda/*.zip` from `archive_file` (see `terraform-infra/locals.tf` → modules get `assets_dir` / `lambda_build_dir`; **gitignored**). |
| **AWS CLI** | **v2** on the machine running `terraform apply` / `destroy` (required for `null_resource` Greengrass **associate-service-role-to-account** in `phase3_ota`). |
| **Other** | **Java 17** (Corretto) on edge for Greengrass Nucleus installer; **HashiCorp providers:** `aws`, `awscc`, `archive`, `random`, `null`. |

---

## Greengrass components and deployment

| Name | Version source | Notes |
|------|----------------|--------|
| **com.robot.Flywheel** | **1.0.6** (fixed in recipe + fleet deployment) | Artifact: `s3://…/artifacts/edge_flywheel.py` |
| **com.robot.VisionSystem** | **`var.vision_system_version`** (default **1.0.2**) | Recipe + deployment must match; HARD dep on **com.robot.AiModel** exact **`var.ai_model_baseline_version`** (default **1.0.0**) |
| **com.robot.AiModel** (baseline) | **`var.ai_model_baseline_version`** (default **1.0.0**) | Terraform recipe + fleet deployment: artifact **`…/sagemaker-output/neo-compiled/model.tar.gz`** in current artifacts bucket (deterministic; avoids stale account-wide versions). |
| **com.robot.AiModel** (OTA) | **Dynamic** (Lambda `ota_deployer`, semver from timestamp) | Additional versions published to things; fleet stays on baseline until **`ai_model_baseline_version`** / deployment updated. |

| Deployment | Value |
|------------|--------|
| **Greengrass deployment name** | `robotics-flywheel-simulated-fleet` |
| **Target** | IoT thing group **`simulated-fleet`** |
| **Fleet deployment components** | `com.robot.Flywheel` @ 1.0.6, `com.robot.VisionSystem` @ `var.vision_system_version`, **`com.robot.AiModel` @ `var.ai_model_baseline_version`** |

---

## IoT Core

| Resource | Name |
|----------|------|
| **Thing group** | `simulated-fleet` |
| **Thing** (Greengrass provision; user data) | `Robot-Alpha-01` |
| **Thing** (Terraform, simulator placeholder) | `FleetSimulatorGateway` |
| **Topic rule** | `robot_telemetry_fleet_to_dynamodb` |
| **MQTT topic (rule SQL)** | `telemetry/fleet` |

---

## IAM roles (Terraform-created names)

| Role name | Purpose |
|-----------|---------|
| **RoboticsEdgeRole** | EC2 instance profile; edge S3 / IoT / Greengrass API |
| **RoboticsEdgeInstanceProfile** | Instance profile attached to edge EC2 |
| **sagemaker_execution_role** | SageMaker training jobs (from `TrafficCop`); S3 includes **`…/sagemaker-output/*`** (training + **`neo-compiled/`** via bucket `/*` object ARNs) |
| **sagemaker_neo_compilation_role** | Assumed by SageMaker for **Neo** `CreateCompilationJob` reads (training artifacts) and writes under **`sagemaker-output/neo-compiled/`** |
| **lambda_execution_role** | **TrafficCop** Lambda |
| **neo_compiler_lambda_role** | **neo_compiler** Lambda: `DescribeTrainingJob`, `CreateCompilationJob`, `iam:PassRole` → **`sagemaker_neo_compilation_role`** only (with `iam:PassedToService`) |
| **ota_deployer_execution_role** | **ota_deployer** Lambda |
| **GreengrassV2ServiceRole** | Greengrass account service role (CLI association) |
| **IoTRuleRobotTelemetryToDynamoDB** | IoT Rules Engine → DynamoDB |

**Referenced by name (not created by this repo’s role resources):**

| Role / resource | Notes |
|-----------------|--------|
| **GreengrassV2TokenExchangeRole** | Created by Greengrass installer on the edge; Terraform attaches **inline policies** to it (`GreengrassArtifactsAccess`, `GreengrassOtaArtifactsRead`). |

**Attached AWS managed policies (examples):**

- `arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore` → **RoboticsEdgeRole**
- `arn:aws:iam::aws:policy/AmazonSageMakerFullAccess` → **sagemaker_execution_role**
- `arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole` → **TrafficCop**, **neo_compiler**, **ota_deployer**
- `arn:aws:iam::aws:policy/service-role/AWSGreengrassResourceAccessRolePolicy` → **GreengrassV2ServiceRole**

---

## Lambda functions

| Function name | Handler |
|---------------|---------|
| **TrafficCop** | `lambda_handler.lambda_handler` |
| **neo_compiler** | `neo_compiler.lambda_handler` |
| **ota_deployer** | `ota_deployer.lambda_handler` |

**TrafficCop** is packaged as a **Lambda container image** (ECR) so the SageMaker Python SDK fits; the previous zip+layer approach exceeded Lambda **layer** upload size limits. Env: **`SAGEMAKER_ROLE_ARN`**, **`ARTIFACTS_BUCKET_NAME`** (and legacy **`ARTIFACTS_BUCKET`**) for SageMaker **`OutputDataConfig`**; **`TELEMETRY_BUCKET_NAME`**, **`SAGEMAKER_SUBMIT_S3_URI`**, **`USE_SAGEMAKER_SDK`**. Training job tuning: **`SAGEMAKER_INSTANCE_TYPE`** (default **`ml.m5.xlarge`**), **`ENABLE_MANAGED_SPOT_TRAINING`**, **`SAGEMAKER_MAX_RUNTIME_SECONDS`**, **`SAGEMAKER_MAX_WAIT_SECONDS`**. Triggers training only after **10** objects under **`telemetry/inbox/`** (see **`MIN_INBOX_OBJECTS`**); Lambda timeout **120s** in Terraform.

**neo_compiler** env: **`NEO_COMPILATION_ROLE_ARN`**, **`ARTIFACTS_BUCKET_NAME`** (model artifacts bucket id), **`NEO_OUTPUT_S3_URI`** (`…/sagemaker-output/neo-compiled`), **`NEO_DATA_INPUT_CONFIG`**, **`NEO_PYTORCH_FRAMEWORK_VERSION`** (default **1.8** — Neo allows **1.7 or 1.8** for this target, not 1.13/2.x).

**ota_deployer** env: **`ARTIFACTS_BUCKET_NAME`**, **`IOT_THING_NAME`** default **`Robot-Alpha-01`**; **`OTA_NEO_COMPILED_PREFIX`** set from **`module.phase3_ota`** to match **`ota_s3_filter_prefix`** (same value root derives from **`module.sagemaker_neo.neo_compiled_key_prefix`**).

**EventBridge:** rule **`sagemaker-training-completed-neo`** on **`aws.sagemaker` / SageMaker Training Job State Change** with **`TrainingJobStatus == Completed`** → invokes **neo_compiler** (scoped **`lambda:InvokeFunction`** permission to that rule ARN).

**Lambda deployment zips (Terraform `archive_file`, under `build/lambda/`):** **`traffic_cop.zip`** ← `assets/lambda_handler.py`; **`neo_compiler.zip`** ← `assets/neo_compiler.py`; **`ota_deployer.zip`** ← `assets/ota_deployer.py`.

---

## S3

| Bucket naming pattern | Purpose |
|------------------------|---------|
| `robotics-edge-telemetry-<8-hex>` | Telemetry uploads |
| `robotics-sagemaker-artifacts-<8-hex>` | Model artifacts, Greengrass artifact objects, OTA trigger prefix |

**Stable object keys / prefixes (logical):**

- Optional Terraform seed: **`sagemaker-output/model.tar.gz`** (or override via **`var.baseline_model_s3_key`**) from local **`model.tar.gz`** (default **`/Users/user/Personal/model.tar.gz`**) — see **`module.storage`** `aws_s3_object.baseline_yolov8`; does **not** by itself start Neo or OTA (those follow training / Neo outputs).
- OTA baseline (after notification exists): **`module.phase3_ota`** **`aws_s3_object.baseline_ai_model`** → **`sagemaker-output/neo-compiled/model.tar.gz`** from **`var.baseline_ai_model_source`** (default **`/Users/user/Personal/model.tar.gz`**) to invoke **ota_deployer** on apply.
- `artifacts/edge_flywheel.py`, `artifacts/robot_vision.py`
- `telemetry/inbox/`, `telemetry/archive/` (TrafficCop logic)
- `sagemaker-output/<training-job>/…` (training **ModelArtifacts**)
- `sagemaker-output/neo-compiled/…` (Neo ARM64 outputs; **S3 notification** + **ota_deployer** filter: prefix **`sagemaker-output/neo-compiled/`**, suffix **`.tar.gz`**)

---

## DynamoDB

| Table name | Partition key |
|------------|----------------|
| **RobotTelemetry** | `message_id` (String) |

---

## VPC / compute (named where fixed)

| Resource | Name or pattern |
|----------|------------------|
| **Security group** | `robotics-edge-sg` |
| **EC2** | No fixed `Name` tag in Terraform; type **t4g.small**, AL2023 **arm64** |

---

## Done vs pending

### Done (in repo / Terraform today)

- Modular Terraform root: network, storage, telemetry IoT + DynamoDB, EC2 IAM, SageMaker + TrafficCop Lambda, **Stage 3 Neo** (**`modules/sagemaker_neo`**: **neo_compiler** Lambda, Neo compilation IAM role, EventBridge rule/target), Greengrass components + fleet deployment, Phase 3 OTA Lambda + S3 notification on **Neo** artifacts (prefix from **`module.sagemaker_neo.neo_compiled_key_prefix`**).
- Edge bootstrap (**`terraform-infra/assets/user_data.tftpl`**, rendered by **`modules/compute`**): Greengrass Nucleus provision, SSM agent, sample images (**no** mock SageMaker / `model.tar.gz` upload).
- Greengrass **Flywheel** + **VisionSystem** + baseline **`com.robot.AiModel`** on thing group (fleet deployment pins **`ai_model_baseline_version`**); additional **AiModel** versions via OTA Lambda when Neo writes **`sagemaker-output/neo-compiled/*.tar.gz`**.
- DynamoDB ingestion path for **`telemetry/fleet`** via IoT rule.
- TrafficCop batch logic (**10** inbox objects → archive → `CreateTrainingJob`) in code; SageMaker execution role + S3 access wired; **S3 `ObjectCreated` on `telemetry/inbox/`** invokes **TrafficCop** (`modules/sagemaker_lambda`); training **Completed** events trigger **neo_compiler** → **`CreateCompilationJob`** (PyTorch → **LINUX / ARM64**).

### Pending / not in scope of current Terraform

- **EventBridge scoping** (today: any account training job **Completed** triggers Neo; tighten with tags / name prefixes for production).
- **CI simulation gate** (e.g. GitHub Actions + Docker) from `project_doc`.
- **Automated Greengrass rollback** policy for failed model deploys.
- **Production hardening:** least-privilege IAM (`iot:*` / `greengrass:*` on edge), remote Terraform state, `force_destroy` off S3, optional VPC endpoints.
- **Single merged deployment story** for thing vs thing-group (OTA targets a thing; fleet deployment includes baseline AiModel + Flywheel + VisionSystem).

---

*Regenerate or bump this file when you rename resources in Terraform or change default versions.*
