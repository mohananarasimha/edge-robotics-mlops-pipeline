variable "assets_dir" {
  type        = string
  description = "Absolute path to the Terraform root `assets/` directory (Greengrass artifact sources)."
}

variable "telemetry_bucket_id" {
  type = string
}

variable "model_artifacts_bucket_id" {
  type = string
}

variable "vision_system_version" {
  type        = string
  description = "Must match fleet deployment (exact semver)."
}

variable "ai_model_baseline_version" {
  type        = string
  description = "Terraform-managed baseline com.robot.AiModel version; VisionSystem and fleet deployment pin to this version."
}
