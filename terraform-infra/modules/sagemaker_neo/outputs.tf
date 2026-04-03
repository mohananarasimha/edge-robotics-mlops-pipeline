output "neo_compiler_lambda_arn" {
  description = "ARN of the neo_compiler Lambda function."
  value       = aws_lambda_function.neo_compiler.arn
}

output "neo_compiler_function_name" {
  description = "Function name of the neo_compiler Lambda."
  value       = aws_lambda_function.neo_compiler.function_name
}

output "sagemaker_neo_compilation_role_arn" {
  description = "IAM role ARN passed to SageMaker CreateCompilationJob."
  value       = aws_iam_role.sagemaker_neo_compilation.arn
}

output "neo_compiler_lambda_role_arn" {
  description = "IAM execution role ARN for the neo_compiler Lambda."
  value       = aws_iam_role.neo_compiler_lambda.arn
}

output "cloudwatch_event_rule_arn" {
  description = "EventBridge rule ARN that invokes neo_compiler on training Completed."
  value       = aws_cloudwatch_event_rule.sagemaker_training_completed_neo.arn
}

output "cloudwatch_event_rule_name" {
  description = "EventBridge rule name."
  value       = aws_cloudwatch_event_rule.sagemaker_training_completed_neo.name
}

output "neo_output_s3_uri" {
  description = "S3 URI prefix (no trailing slash) where Neo writes compiled artifacts."
  value       = local.neo_output_s3_uri
}

output "neo_compiled_key_prefix" {
  description = "Object key prefix (no leading slash) for Neo outputs under the artifacts bucket."
  value       = local.neo_output_prefix
}
