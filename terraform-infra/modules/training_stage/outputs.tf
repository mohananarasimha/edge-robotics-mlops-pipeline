output "sagemaker_execution_role_arn" {
  value       = aws_iam_role.sagemaker_execution_role.arn
  description = "Pass to CreateTrainingJob RoleArn / debug script SAGEMAKER_ROLE_ARN."
}

output "sagemaker_training_submit_s3_uri" {
  description = "train.py bundle for HyperParameters.sagemaker_submit_directory."
  value       = "s3://${var.model_artifacts_bucket_id}/${local.sagemaker_training_source_key}"
}
