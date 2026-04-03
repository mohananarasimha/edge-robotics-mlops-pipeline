output "robot_telemetry_table_name" {
  value = aws_dynamodb_table.robot_telemetry.name
}

output "robot_telemetry_table_arn" {
  value = aws_dynamodb_table.robot_telemetry.arn
}
