# Closed-Loop Robotics AI Pipeline: Edge Ingestion & OTA Deployment

![Terraform](https://img.shields.io/badge/Terraform-1.5+-purple) ![AWS](https://img.shields.io/badge/AWS-IoT%20Core%20%7C%20Greengrass%20%7C%20SageMaker-FF9900) ![Python](https://img.shields.io/badge/Python-3.10+-blue)

> **[🎥 Watch the 3-Minute Architecture & Deployment Demo Here]** *(Insert your Loom/YouTube link here later)*

![Architecture Diagram]![Robotics Edge MLOps Pipeline Architecture](docs/robotics-edge-mlops-pipeline-architecture.png)
*Detailed telemetry routing documentation: [`docs/telemetry-ingestion-pipeline.md`](docs/telemetry-ingestion-pipeline.md)*

## Executive Summary & The Business Problem
Standard cloud-inference MLOps fails in physical robotics due to intermittent warehouse networks, thermal constraints, and edge computing limits. This repository serves as a reference architecture for an **Active Learning Data Flywheel** applied to an autonomous fleet. 

It solves three primary edge constraints:
1. **Hostile Networking:** Bypassing HTTP REST APIs in favor of lightweight MQTT over mTLS for intermittent telemetry streaming.
2. **Hardware Constraints:** Utilizing AWS SageMaker Neo to compile PyTorch models specifically for ARM64 edge targets to reduce memory footprint.
3. **Fleet Management:** Orchestrating Over-The-Air (OTA) A/B rollouts using AWS IoT Greengrass without bricking remote hardware.

---

## ⚙️ The Data Flywheel Architecture

This pipeline operates as a continuous closed loop:
1. **Edge Telemetry:** Simulated physical edge devices stream JSON telemetry and low-confidence inference data via `MQTT` to **AWS IoT Core**.
2. **Data Routing:** IoT SQL Rules route flagged data directly into **Amazon DynamoDB** and raw images into **S3** for historical analysis.
3. **Model Compilation:** **AWS SageMaker Neo** compiles retrained AI models specifically for `ARM64` hardware (simulated via EC2 Graviton).
4. **OTA Deployment:** **AWS IoT Greengrass** orchestrates the secure, rolling deployment of the compiled model back to the edge device.

---

## 🚀 Quick Start (Infrastructure as Code)

The entire cloud infrastructure is codified using Terraform. 
* **Default Region:** `us-east-1`
* **Simulated Hardware:** `t4g.small` (ARM64 EC2 instance acting as the physical robot).

```bash
cd terraform-infra
terraform init
terraform plan
terraform apply
Note: Reach the edge EC2 instance via AWS Systems Manager (SSM) Session Manager. Inbound SSH is disabled on the edge security group to mimic strict physical hardware security.

📂 Repository Layout
Plaintext
robotics-edge-ingestion-pipeline/
├── README.md
├── architecture_state.md
├── project_doc/                            # Deep-dive goals and narrative
├── robot_fleet_simulator.py                # Python MQTT fleet simulator
├── docs/
│   ├── telemetry-ingestion-pipeline.md     # Pipeline documentation
│   └── IOT telemetry ingestion pipeline architecture.png
└── terraform-infra/                        # Single Terraform Root
    ├── main.tf
    ├── greengrass_deployment.tf
    ├── variables.tf / locals.tf
    ├── outputs.tf
    ├── assets/                             # Edge scripts and Lambda sources
    └── modules/
        ├── network/
        ├── storage/
        ├── sagemaker_neo/
        └── phase3_ota/
(Note: For isolated training debugging, switch to the training-sandbox branch and reference terraform-infra/README-TRAINING-SANDBOX.md)

⚠️ Cost and Safety Warning (Lab Defaults)
This is a functional reference architecture designed for demonstration.

Cost: EC2 Graviton and SageMaker instances accrue hourly charges when left running. Run terraform destroy when not actively testing. S3 buckets are set to force_destroy = true for easy lab teardown.

Security: Edge IAM roles are intentionally broad (iot:*, greengrass:* on the instance profile) for development speed. Implement principle of least privilege (PoLP) before adapting for production deployment.


***

### Why this specific layout works:
1. **The Visuals:** It puts the "Play" button for a video and the architecture diagram at the very top. This proves the project is real immediately.
2. **The Vocabulary:** Terms like "Hostile Networking," "Active Learning Data Flywheel," and "ARM64 Edge Targets" are specifically injected into the Executive Summary. These are the exact keywords European IoT recruiters are searching for.
3. **Retains Your Code:** It keeps your repo layout and quick start guide exactly as you wrote it, maintaining the technical utility of the README.