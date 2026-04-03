variable "assets_dir" {
  type        = string
  description = "Absolute path to the Terraform root assets directory (typically …/terraform-infra/assets)."
}

variable "lambda_build_dir" {
  type        = string
  description = "Directory for generated Lambda zip packages, gitignored (typically …/terraform-infra/build/lambda)."
}

variable "telemetry_bucket_arn" {
  type = string
}

variable "telemetry_bucket_id" {
  type        = string
  description = "Telemetry S3 bucket name (id) for S3 -> TrafficCop notification."
}

variable "model_artifacts_bucket_arn" {
  type = string
}

variable "model_artifacts_bucket_id" {
  type = string
}
