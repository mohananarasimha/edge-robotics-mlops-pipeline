variable "assets_dir" {
  type        = string
  description = "Path to terraform-infra/assets (contains train.py)."
}

variable "lambda_build_dir" {
  type        = string
  description = "Gitignored build dir for generated tar.gz (e.g. terraform-infra/build/lambda)."
}

variable "telemetry_bucket_arn" {
  type = string
}

variable "model_artifacts_bucket_arn" {
  type = string
}

variable "model_artifacts_bucket_id" {
  type = string
}
