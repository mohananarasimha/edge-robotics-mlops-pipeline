output "simulated_fleet_thing_group_arn" {
  value = aws_iot_thing_group.simulated_fleet.arn
}

output "simulated_fleet_thing_group_name" {
  value = aws_iot_thing_group.simulated_fleet.name
}

output "flywheel_component_version" {
  value       = local.flywheel_component_version
  description = "Published com.robot.Flywheel version; keep in sync with awscc_greengrassv2_deployment in root greengrass_deployment.tf."
}

