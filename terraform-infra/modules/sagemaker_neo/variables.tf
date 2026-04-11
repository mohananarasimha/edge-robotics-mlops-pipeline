variable "assets_dir" {
  type        = string
  description = "Absolute path to the Terraform root `assets/` directory (Lambda sources)."
}

variable "lambda_build_dir" {
  type        = string
  description = "Directory for generated Lambda .zip packages (gitignored)."
}

variable "model_artifacts_bucket_id" {
  type        = string
  description = "S3 bucket id (name) for SageMaker model artifacts and Neo outputs."
}

variable "model_artifacts_bucket_arn" {
  type        = string
  description = "S3 bucket ARN for model artifacts; used to scope Neo compilation IAM."

  validation {
    condition = (
      startswith(var.model_artifacts_bucket_arn, "arn:") &&
      strcontains(var.model_artifacts_bucket_arn, ":s3:::")
    )
    error_message = "model_artifacts_bucket_arn must be an S3 bucket ARN (arn:...:s3:::bucket)."
  }
}

variable "sagemaker_artifacts_key_prefix" {
  type        = string
  description = "Key prefix where training jobs write ModelArtifacts (Neo reads from here)."
  default     = "sagemaker-output"
}

variable "neo_compiled_key_prefix" {
  type        = string
  description = "Key prefix under the artifacts bucket for Neo compilation outputs (no leading/trailing slashes). Simulation gate watches neo-compiled/jobs/; use jobs/ for new artifacts."
  default     = "sagemaker-output/neo-compiled/jobs"
}

variable "lambda_function_name" {
  type        = string
  description = "AWS Lambda function name for the Neo compiler."
  default     = "neo_compiler"
}

variable "lambda_runtime" {
  type        = string
  description = "Lambda runtime for neo_compiler."
  default     = "python3.10"
}

variable "lambda_timeout_seconds" {
  type        = number
  description = "Lambda timeout in seconds."
  default     = 60

  validation {
    condition     = var.lambda_timeout_seconds >= 1 && var.lambda_timeout_seconds <= 900
    error_message = "lambda_timeout_seconds must be between 1 and 900."
  }
}

variable "lambda_memory_size" {
  type        = number
  description = "Lambda memory in MB."
  default     = 128

  validation {
    condition     = var.lambda_memory_size >= 128 && var.lambda_memory_size <= 10240 && var.lambda_memory_size % 64 == 0
    error_message = "lambda_memory_size must be 128–10240 and a multiple of 64."
  }
}

variable "neo_compiler_source_file" {
  type        = string
  description = "Override path to neo_compiler.py; when null, uses assets_dir/neo_compiler.py."
  default     = null
  nullable    = true
}

variable "compilation_job_role_name" {
  type        = string
  description = "IAM role name assumed by SageMaker for CreateCompilationJob (S3 read/write scoped to prefixes)."
  default     = "sagemaker_neo_compilation_role"
}

variable "lambda_execution_role_name" {
  type        = string
  description = "IAM role name for the neo_compiler Lambda execution role."
  default     = "neo_compiler_lambda_role"
}

variable "eventbridge_rule_name" {
  type        = string
  description = "EventBridge rule name for SageMaker training job Completed events."
  default     = "sagemaker-training-completed-neo"
}

variable "eventbridge_rule_description" {
  type        = string
  description = "Human-readable description for the EventBridge rule."
  default     = "Invoke Neo compiler when a SageMaker training job reaches Completed"
}

variable "neo_data_input_config" {
  type        = string
  description = "JSON string passed to Neo InputConfig.DataInputConfig (e.g. tensor shape for PyTorch)."
  default     = "{\"images\": [1, 3, 640, 640]}"
}

variable "neo_pytorch_framework_version" {
  type        = string
  description = "Neo InputConfig FrameworkVersion for PYTORCH. With TargetPlatform LINUX/ARM64, SageMaker Neo only supports 1.7 or 1.8 (not 2.x or 1.13)."
  default     = "1.8"
}

variable "compilation_max_runtime_seconds" {
  type        = number
  description = "Neo compilation job MaxRuntimeInSeconds."
  default     = 3600

  validation {
    condition     = var.compilation_max_runtime_seconds >= 1
    error_message = "compilation_max_runtime_seconds must be >= 1."
  }
}

variable "eventbridge_event_pattern" {
  type        = string
  description = <<-EOT
    JSON string EventBridge event pattern. Override to scope by training job name, tags, or account guardrails.
    Default: all SageMaker training jobs in this account/region reporting Completed.
  EOT
  default     = null
  nullable    = true
}
