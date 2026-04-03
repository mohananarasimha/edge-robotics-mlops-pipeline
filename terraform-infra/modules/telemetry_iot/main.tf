resource "aws_dynamodb_table" "robot_telemetry" {
  name         = "RobotTelemetry"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "message_id"

  attribute {
    name = "message_id"
    type = "S"
  }
}

resource "aws_iam_role" "iot_telemetry_to_dynamodb" {
  name = "IoTRuleRobotTelemetryToDynamoDB"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "iot.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "iot_telemetry_to_dynamodb_put" {
  name = "AllowPutRobotTelemetry"
  role = aws_iam_role.iot_telemetry_to_dynamodb.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "PutTelemetryItems"
        Effect = "Allow"
        Action = [
          "dynamodb:PutItem"
        ]
        Resource = aws_dynamodb_table.robot_telemetry.arn
      }
    ]
  })
}

resource "aws_iot_thing" "fleet_simulator_gateway" {
  name = "FleetSimulatorGateway"
}

resource "aws_iot_topic_rule" "telemetry_fleet_to_dynamodb" {
  name        = "robot_telemetry_fleet_to_dynamodb"
  description = "Write all fields from telemetry/fleet to RobotTelemetry via dynamodbv2"
  enabled     = true
  sql         = "SELECT * FROM 'telemetry/fleet'"
  sql_version = "2016-03-23"

  dynamodbv2 {
    role_arn = aws_iam_role.iot_telemetry_to_dynamodb.arn

    put_item {
      table_name = aws_dynamodb_table.robot_telemetry.name
    }
  }
}
