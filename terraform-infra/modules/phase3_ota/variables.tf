variable "assets_dir" {
  type        = string
  description = "Absolute path to the Terraform root `assets/` directory."
}

variable "lambda_build_dir" {
  type        = string
  description = "Directory for generated Lambda .zip packages (gitignored)."
}

variable "model_artifacts_bucket_id" {
  type = string
}

variable "model_artifacts_bucket_arn" {
  type = string
}

variable "greengrass_token_exchange_role_name" {
  type        = string
  default     = "GreengrassV2TokenExchangeRole"
  description = "IAM role Greengrass uses for TES / artifact access (created at core provision time)."
}

variable "ota_s3_filter_prefix" {
  type        = string
  description = "S3 key prefix for ObjectCreated events that invoke ota_deployer (approved artifacts; must end with /)."
  default     = "sagemaker-output/neo-approved/"
}

variable "enable_s3_direct_ota_trigger" {
  type        = bool
  description = "When true, the artifacts bucket notifies ota_deployer on neo-compiled .tar.gz. Set false when simulation_gate handles that prefix and forwards to OTA."
  default     = true
}

variable "enable_baseline_ai_model_ota_trigger" {
  type        = bool
  description = "After OTA notification + Lambda permission exist, upload model.tar.gz under neo-compiled/ to invoke ota_deployer on apply."
  default     = true
}

variable "baseline_ai_model_source" {
  type        = string
  description = "Absolute path to local model.tar.gz for OTA baseline upload (neo-compiled/ key)."
  default     = "/Users/user/Personal/model.tar.gz"
}


variable "manage_baseline_model_object_in_phase3" {
  type        = bool
  description = "When true, phase3 uploads baseline model.tar.gz to neo-compiled/ (conflicts with Greengrass placeholder at same key; keep false if module.greengrass manages that object)."
  default     = false
}
