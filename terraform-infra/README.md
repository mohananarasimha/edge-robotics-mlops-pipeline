# Terraform (`terraform-infra`)

## Full pipeline root

The root stack wires the end-to-end robotics pipeline: **network**, **storage**, **telemetry IoT**,
**edge IAM**, **Greengrass components**, **TrafficCop + SageMaker** (`modules/sagemaker_lambda`),
**Neo**, **OTA**, and **edge compute**. See **[PIPELINE.md](PIPELINE.md)** for module list,
TrafficCop behavior, and test order.

**Greengrass fleet deployments** are **not** defined as Terraform resources here; see
**[GREENGRASS_DEPLOYMENT.md](GREENGRASS_DEPLOYMENT.md)**.

**Requirements:** Terraform `>= 1.5`, providers **`aws`**, **`awscc`**, **`archive`**, **`random`**,
**`null`**. Region: **`var.aws_region`** (default `us-east-1`). **Docker** + **AWS CLI v2** to build and
push the **TrafficCop** image to ECR (`modules/sagemaker_lambda`). AWS CLI v2 for `phase3_ota`
local-exec.

**Sandbox-only docs:** [README-TRAINING-SANDBOX.md](README-TRAINING-SANDBOX.md) (historical; root no
longer uses `module.training_stage`—training tarball + role are in `module.sagemaker_lambda`).

## Layout

| Path | Role |
|------|------|
| [`main.tf`](main.tf) | All pipeline modules |
| [`variables.tf`](variables.tf) | Region, VPC, Greengrass versions, OTA toggles, baselines |
| [`outputs.tf`](outputs.tf) | Buckets, Lambdas, roles, Neo, edge instance |
| [`locals.tf`](locals.tf) | `assets_dir`, `lambda_build_dir` |
| [`assets/`](assets/) | Lambdas, `train.py`, Greengrass script sources |
| [`scripts/debug_sagemaker_training.py`](scripts/debug_sagemaker_training.py) | SDK training debug (shared with TrafficCop) |

See **[`architecture_state.md`](../architecture_state.md)** for named AWS resources and conventions.
