output "telemetry_bucket_id" {
  value = aws_s3_bucket.telemetry.id
}

output "telemetry_bucket_arn" {
  value = aws_s3_bucket.telemetry.arn
}

output "model_artifacts_bucket_id" {
  value = aws_s3_bucket.model_artifacts.id
}

output "model_artifacts_bucket_arn" {
  value = aws_s3_bucket.model_artifacts.arn
}

output "baseline_yolov8_s3_uri" {
  description = "s3:// URI of the baseline upload when the object was created."
  value       = length(aws_s3_object.baseline_yolov8) > 0 ? "s3://${aws_s3_bucket.model_artifacts.id}/${aws_s3_object.baseline_yolov8[0].key}" : null
}
