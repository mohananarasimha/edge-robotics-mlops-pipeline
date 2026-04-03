output "instance_profile_name" {
  value = aws_iam_instance_profile.robotics_edge.name
}

output "edge_role_arn" {
  value = aws_iam_role.robotics_edge.arn
}
