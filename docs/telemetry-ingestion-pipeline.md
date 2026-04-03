# MQTT → DynamoDB slice

Companion to the diagram **[IOT telemetry ingestion pipeline architecture.png](IOT%20telemetry%20ingestion%20pipeline%20architecture.png)**. For **repo layout and Terraform commands**, see [root `README.md`](../README.md) and [`terraform-infra/README.md`](../terraform-infra/README.md). For **overall product and pipeline intent**, see [`project_doc`](../project_doc).

## Diagram

![Industrial IoT telemetry ingestion pipeline architecture](IOT%20telemetry%20ingestion%20pipeline%20architecture.png)

## Terraform

Resources are in **`terraform-infra/modules/telemetry_iot`**: DynamoDB table **`RobotTelemetry`**, IAM role for the rule engine, IoT topic rule on **`telemetry/fleet`** → DynamoDB put_item, IoT thing **`FleetSimulatorGateway`**. Deployed with the rest of the stack from **`terraform-infra/`** only.

## Wire-up (this path only)

Publish JSON to **`telemetry/fleet`** (e.g. [`robot_fleet_simulator.py`](../robot_fleet_simulator.py) with mTLS). The rule writes matching payloads into **`RobotTelemetry`**. This path is **independent** of how Greengrass or S3 telemetry prefixes are used elsewhere.

## MQTT + DynamoDB (why)

Lightweight pub/sub for edge links; flexible items without a fixed relational schema.
