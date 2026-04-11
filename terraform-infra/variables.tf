variable "aws_region" {
  type        = string
  description = "AWS region for all resources"
  default     = "us-east-1"
}

variable "vpc_cidr" {
  type        = string
  description = "VPC IPv4 CIDR for edge simulation"
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  type        = string
  description = "Public subnet for edge instance"
  default     = "10.0.1.0/24"
}

variable "edge_instance_type" {
  type        = string
  description = "ARM64 Graviton instance type for simulated Greengrass edge"
  default     = "t4g.small"
}

variable "enable_baseline_yolov8_upload" {
  type        = bool
  description = "Upload optional local file into model artifacts bucket at apply time"
  default     = false
}

variable "baseline_yolov8_local_path" {
  type        = string
  description = "Absolute path to file when enable_baseline_yolov8_upload is true"
  default     = "/Users/user/Personal/model.tar.gz"
}

variable "baseline_model_s3_key" {
  type        = string
  description = "Object key for optional baseline upload under model artifacts bucket"
  default     = "sagemaker-output/model.tar.gz"
}

variable "vision_system_version" {
  type        = string
  description = "Greengrass com.robot.VisionSystem semver (must match deployment)"
  default     = "1.0.2"
}

variable "ai_model_baseline_version" {
  type        = string
  description = "Greengrass com.robot.AiModel baseline semver"
  default     = "1.0.0"
}

variable "greengrass_core_thing_name" {
  type        = string
  description = "IoT thing name for the Greengrass core (must match user-data / device identity)."
  default     = "Robot-Alpha-01"
}

variable "greengrass_token_exchange_role_name" {
  type        = string
  description = "IAM role name Greengrass TES uses for artifact access (often created on device)"
  default     = "GreengrassV2TokenExchangeRole"
}

variable "ota_s3_filter_prefix" {
  type        = string
  description = "S3 prefix for OTA Lambda (approved artifacts only; default neo-approved/)"
  default     = "sagemaker-output/neo-approved/"
}

variable "neo_simulation_jobs_prefix" {
  type        = string
  description = "S3 prefix where Neo writes job outputs; simulation_gate watches this path (ObjectCreated .tar.gz)."
  default     = "sagemaker-output/neo-compiled/jobs/"
}

variable "neo_simulation_failed_prefix" {
  type        = string
  description = "S3 prefix for JSON failure markers when simulation_gate rejects an artifact."
  default     = "sagemaker-output/neo-simulation-failed/"
}

variable "enable_baseline_ai_model_ota_trigger" {
  type        = bool
  description = "Upload baseline model.tar.gz to neo-approved/ after OTA wiring (needs local file)"
  default     = false
}

variable "baseline_ai_model_source" {
  type        = string
  description = "Absolute path to local model.tar.gz when baseline OTA trigger is enabled"
  default     = "/Users/user/Personal/model.tar.gz"
}

variable "manage_baseline_model_object_in_phase3" {
  type        = bool
  description = "When true with enable_baseline_ai_model_ota_trigger, Terraform uploads baseline model.tar.gz to neo-approved/ (root), outside neo-compiled/jobs/."
  default     = false
}
