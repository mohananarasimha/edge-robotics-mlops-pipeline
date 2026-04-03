# Robotics edge ingestion and MLOps pipeline

Repository for **AWS Terraform**, **edge/Greengrass assets**, and a small **MQTT simulator**. **Goals, pipeline stages, and product narrative** live in **[`project_doc`](project_doc)** — that file is the single place for end-to-end intent; these READMEs only orient you in the repo and in Terraform.

---

## What is in this repo

| Area | Where |
|------|--------|
| **Terraform (single root)** | [`terraform-infra/`](terraform-infra/) — on **training-debug branches**, see [`terraform-infra/README-TRAINING-SANDBOX.md`](terraform-infra/README-TRAINING-SANDBOX.md) for a minimal SageMaker-only stack; full pipeline modules remain in the repo for **`main`**. |
| **Scripts / user data / Lambda sources** | [`terraform-infra/assets/`](terraform-infra/assets/) |
| **MQTT fleet simulator** | [`robot_fleet_simulator.py`](robot_fleet_simulator.py) (certs / IoT endpoint required locally) |
| **Diagram: MQTT → DynamoDB** | [`docs/IOT telemetry ingestion pipeline architecture.png`](docs/IOT%20telemetry%20ingestion%20pipeline%20architecture.png) and [`docs/telemetry-ingestion-pipeline.md`](docs/telemetry-ingestion-pipeline.md) |
| **CI simulation gate (TorchScript)** | [`simulation/`](simulation/) — load / inference / latency / golden regression; [`.github/workflows/simulation-gate.yml`](.github/workflows/simulation-gate.yml) |

---

## Quick start (infrastructure)

```bash
cd terraform-infra
terraform init
terraform plan
terraform apply
terraform output
```

- Default region **`us-east-1`**; override with **`-var="aws_region=..."`**.
- **AWS CLI v2** on the machine running `apply` (full stack on **main** may use `local-exec` for Greengrass service-role steps; training-sandbox does not).
- Reach EC2 via **SSM Session Manager** (no inbound SSH on the edge security group).

More detail: **[`terraform-infra/README.md`](terraform-infra/README.md)** (this branch may be training-sandbox only). Architecture snapshot: **[`architecture_state.md`](architecture_state.md)**.

---

## Repository layout

```
robotics-edge-ingestion-pipeline/
├── README.md
├── architecture_state.md
├── project_doc
├── requirements.txt
├── robot_fleet_simulator.py
├── docs/
│   ├── telemetry-ingestion-pipeline.md
│   └── IOT telemetry ingestion pipeline architecture.png
└── terraform-infra/
    ├── README.md
    ├── main.tf
    ├── locals.tf
    ├── greengrass_deployment.tf
    ├── variables.tf
    ├── providers.tf
    ├── versions.tf
    ├── backend.tf
    ├── outputs.tf
    ├── .gitignore
    ├── assets/
    ├── build/          # generated Lambda zips (gitignored)
    └── modules/
        ├── network/
        ├── storage/
        ├── sagemaker_neo/
        ├── phase3_ota/
        └── …
```

---

## Cost and safety (lab defaults)

- **EC2** / **SageMaker** cost money when left running.
- S3 buckets use **`force_destroy`** in Terraform for easier teardown — tighten for production.
- Edge IAM is **broad** (`iot:*`, `greengrass:*` on the instance role) for development; reduce scope before production.

---

## License

Add a **LICENSE** if you publish the repo.
