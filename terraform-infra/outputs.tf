output "telemetry_bucket_name" {
  description = "Telemetry S3 bucket (Flywheel uploads, TrafficCop inbox prefix)"
  value       = module.storage.telemetry_bucket_id
}

output "model_artifacts_bucket_name" {
  description = "Model artifacts bucket (training output, Neo, OTA)"
  value       = module.storage.model_artifacts_bucket_id
}

output "baseline_yolov8_s3_uri" {
  description = "Present when enable_baseline_yolov8_upload is true"
  value       = module.storage.baseline_yolov8_s3_uri
}

output "vpc_id" {
  value = module.network.vpc_id
}

output "edge_instance_id" {
  value = module.compute.edge_instance_id
}

output "robot_telemetry_table_name" {
  value = module.telemetry_iot.robot_telemetry_table_name
}

output "simulated_fleet_thing_group_name" {
  value = module.greengrass.simulated_fleet_thing_group_name
}
output "greengrass_fleet_deployment_id" {
  description = "Greengrass V2 fleet deployment ID for simulated-fleet (Terraform-managed)."
  value       = awscc_greengrassv2_deployment.simulated_fleet.deployment_id
}


output "traffic_cop_function_arn" {
  value = module.sagemaker_lambda.traffic_cop_function_arn
}

output "traffic_cop_image_uri" {
  description = "TrafficCop Lambda container image (ECR)."
  value       = module.sagemaker_lambda.traffic_cop_image_uri
}

output "traffic_cop_ecr_repository_url" {
  value = module.sagemaker_lambda.traffic_cop_ecr_repository_url
}

output "sagemaker_execution_role_arn" {
  description = "SageMaker execution role for training jobs (debug script + TrafficCop)"
  value       = module.sagemaker_lambda.sagemaker_execution_role_arn
}

output "sagemaker_training_submit_s3_uri" {
  description = "train.py tarball s3 URI (HyperParameters.sagemaker_submit_directory / Terraform upload)"
  value       = module.sagemaker_lambda.sagemaker_training_submit_s3_uri
}

output "neo_compiler_lambda_arn" {
  value = module.sagemaker_neo.neo_compiler_lambda_arn
}

output "simulation_gate_lambda_arn" {
  description = "Simulation gate Lambda (neo-compiled/jobs .tar.gz -> copy to neo-approved/ or failure marker)."
  value       = module.simulation_gate.simulation_gate_lambda_arn
}

output "simulation_gate_lambda_name" {
  value = module.simulation_gate.simulation_gate_lambda_name
}

output "simulation_gate_image_uri" {
  description = "Simulation gate container image URI (ECR)."
  value       = module.simulation_gate.simulation_gate_image_uri
}

output "simulation_gate_ecr_repository_url" {
  value = module.simulation_gate.simulation_gate_ecr_repository_url
}

output "neo_output_s3_uri" {
  value = module.sagemaker_neo.neo_output_s3_uri
}

output "edge_instance_profile_name" {
  value = module.iam_edge.instance_profile_name
}
