output "ota_deployer_function_name" {
  description = "ota_deployer Lambda function name (S3 neo-approved/ -> OTA)."
  value       = aws_lambda_function.ota_deployer.function_name
}

output "ota_deployer_function_arn" {
  value = aws_lambda_function.ota_deployer.arn
}
