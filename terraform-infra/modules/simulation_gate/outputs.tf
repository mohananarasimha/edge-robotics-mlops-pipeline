output "simulation_gate_lambda_arn" {
  value       = aws_lambda_function.simulation_gate.arn
  description = "Simulation gate Lambda ARN (container on ECR)."
}

output "simulation_gate_lambda_name" {
  value       = aws_lambda_function.simulation_gate.function_name
  description = "Simulation gate Lambda function name."
}

output "simulation_gate_image_uri" {
  value       = aws_lambda_function.simulation_gate.image_uri
  description = "Image URI used by the simulation gate Lambda."
}

output "simulation_gate_ecr_repository_url" {
  value       = aws_ecr_repository.simulation_gate.repository_url
  description = "ECR repository URL for simulation gate images."
}
