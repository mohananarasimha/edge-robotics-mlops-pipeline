variable "assets_dir" {
  type        = string
  description = "Terraform root assets/ directory (contains simulation_gate_lambda.py)."
}

variable "model_artifacts_bucket_id" {
  type        = string
  description = "Model artifacts bucket (Neo output, OTA)."
}

variable "model_artifacts_bucket_arn" {
  type = string
}

variable "neo_simulation_jobs_prefix" {
  type        = string
  description = "Prefix where Neo writes job outputs; S3 notifies this Lambda (see root s3_model_artifacts_notifications.tf)."
}

variable "neo_approved_prefix" {
  type        = string
  description = "Approved artifacts prefix; successful gate copies here (OTA watches this prefix)."
}

variable "neo_simulation_failed_prefix" {
  type        = string
  description = "JSON failure markers on gate failure."
}

variable "lambda_function_name" {
  type        = string
  default     = "simulation_gate"
  description = "Published Lambda function name."
}

variable "lambda_memory_mb" {
  type    = number
  default = 512
}

variable "lambda_timeout_seconds" {
  type    = number
  default = 120
}
