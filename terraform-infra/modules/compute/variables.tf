variable "assets_dir" {
  type        = string
  description = "Absolute path to the Terraform root `assets/` directory (e.g. EC2 user_data template)."
}

variable "subnet_id" {
  type = string
}

variable "security_group_id" {
  type = string
}

variable "iam_instance_profile_name" {
  type = string
}

variable "model_artifacts_bucket_id" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "instance_type" {
  type        = string
  default     = "t4g.small"
  description = "ARM64 Graviton instance for simulated edge robot"
}

variable "greengrass_core_thing_name" {
  type        = string
  description = "Greengrass core IoT thing name (installer --thing-name)."
}

variable "greengrass_thing_group_name" {
  type        = string
  description = "IoT thing group the core joins (must match fleet deployment target)."
}

