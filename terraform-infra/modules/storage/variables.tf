variable "enable_baseline_yolov8_upload" {
  type        = bool
  description = "When true, upload the local baseline model file into the model artifacts bucket (set false in CI if the file is absent)."
  default     = true
}

variable "baseline_yolov8_local_path" {
  type        = string
  description = "Absolute path on the machine running terraform to the file to upload (e.g. model.tar.gz)."
  default     = "/Users/user/Personal/model.tar.gz"
}

variable "baseline_model_s3_key" {
  type        = string
  description = "S3 object key under the model artifacts bucket. Default matches common SageMaker output layout; object bytes are still your local file (see module README if you need a real .tar.gz)."
  default     = "sagemaker-output/model.tar.gz"
}
