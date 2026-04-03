# Greengrass fleet deployment (Terraform-managed)

## Model

| Layer | Owns |
| ----- | ---- |
| **Terraform** | Component versions (`module.greengrass`), IoT thing group `simulated-fleet`, and the **fleet deployment** in [`greengrass_deployment.tf`](greengrass_deployment.tf) (`awscc_greengrassv2_deployment`) targeting that group with **`com.robot.Flywheel`** and **`com.robot.VisionSystem` only**. |
| **OTA (`phase3_ota`)** | **Thing-level deployments** for **`com.robot.AiModel`** when new artifacts land under `sagemaker-output/neo-compiled/`. Do not also pin `com.robot.AiModel` on the fleet deployment — Greengrass cannot satisfy fleet `=1.0.0` and thing `=1.x` at once (`NoAvailableComponentVersionException`). |
| **EC2 user-data** | Greengrass Nucleus install, **provisioning** the core thing (`var.greengrass_core_thing_name`, default `Robot-Alpha-01`), **joining** the thing to `simulated-fleet`. No deployment API calls at boot. |
| **Greengrass** | After the core is in the group, the service **reconciles** fleet + any thing-level deployments. |

`hashicorp/aws` does not ship a Greengrass V2 deployment resource; this repo uses **`awscc_greengrassv2_deployment`** so it matches the existing **`awscc_greengrassv2_component_version`** resources.

## Component versions

- `com.robot.Flywheel` — version from `module.greengrass` output `flywheel_component_version` (single source of truth with the published recipe).
- `com.robot.VisionSystem` — `var.vision_system_version`; recipe does **not** hard-depend on a specific `com.robot.AiModel` version (OTA owns the model component).
- `com.robot.AiModel` — Terraform still publishes a **baseline** component (`var.ai_model_baseline_version`) for artifacts and OTA workflows; the **fleet deployment** does not include it.

## First apply / imports

If you already created a deployment for the same target in the console, you may need a one-time **`terraform import`** of `awscc_greengrassv2_deployment.simulated_fleet` or remove the duplicate before apply.

## Verification (post-bootstrap)

Replace `<thing>` with `terraform output -raw` of the core thing name (default `Robot-Alpha-01`).

```bash
aws iot describe-thing --thing-name <thing>
aws iot list-thing-groups-for-thing --thing-name <thing>
aws greengrassv2 list-effective-deployments --core-device-thing-name <thing>
aws greengrassv2 list-installed-components --core-device-thing-name <thing>
```

Reconciliation can take a few minutes after Nucleus starts. Expect fleet components plus any thing-level OTA for `com.robot.AiModel`.
