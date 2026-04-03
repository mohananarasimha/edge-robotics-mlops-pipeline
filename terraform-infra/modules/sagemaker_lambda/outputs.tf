output "traffic_cop_function_arn" {
  value = aws_lambda_function.traffic_cop.arn
}

output "traffic_cop_image_uri" {
  description = "Container image URI for TrafficCop (Lambda package_type Image)."
  value       = aws_lambda_function.traffic_cop.image_uri
}

output "traffic_cop_ecr_repository_url" {
  description = "ECR repository URL for TrafficCop images."
  value       = aws_ecr_repository.traffic_cop.repository_url
}

output "sagemaker_execution_role_arn" {
  value = aws_iam_role.sagemaker_execution_role.arn
}

output "sagemaker_training_submit_s3_uri" {
  description = "s3:// URI for HyperParameters.sagemaker_submit_directory (train.py tarball)."
  value       = "s3://${var.model_artifacts_bucket_id}/${local.sagemaker_training_source_key}"
}
