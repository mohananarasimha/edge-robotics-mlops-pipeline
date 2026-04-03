resource "random_id" "telemetry_bucket_suffix" {
  byte_length = 4
}

resource "random_id" "artifacts_bucket_suffix" {
  byte_length = 4
}

resource "aws_s3_bucket" "telemetry" {
  bucket        = "robotics-edge-telemetry-${random_id.telemetry_bucket_suffix.hex}"
  force_destroy = true
}

resource "aws_s3_bucket" "model_artifacts" {
  bucket        = "robotics-sagemaker-artifacts-${random_id.artifacts_bucket_suffix.hex}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "telemetry" {
  bucket = aws_s3_bucket.telemetry.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_public_access_block" "model_artifacts" {
  bucket = aws_s3_bucket.model_artifacts.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "model_artifacts" {
  bucket = aws_s3_bucket.model_artifacts.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Seed baseline model in the model artifacts bucket from a local file (default source:
# /Users/user/Personal/model.tar.gz -> key baseline_model_s3_key, e.g. sagemaker-output/model.tar.gz).
# Disable with enable_baseline_yolov8_upload=false if the file is absent (e.g. CI).
# This does NOT start SageMaker Neo: Neo runs from EventBridge on training job Completed.
# OTA deployer is triggered only by objects under neo-compiled/ with suffix .tar.gz.
resource "aws_s3_object" "baseline_yolov8" {
  count = var.enable_baseline_yolov8_upload ? 1 : 0

  bucket = aws_s3_bucket.model_artifacts.id
  key    = var.baseline_model_s3_key
  source = var.baseline_yolov8_local_path
  etag   = filemd5(var.baseline_yolov8_local_path)

  depends_on = [aws_s3_bucket_versioning.model_artifacts]
}
