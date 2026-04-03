data "aws_iam_policy_document" "edge_ec2_assume_role" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "robotics_edge" {
  name               = "RoboticsEdgeRole"
  assume_role_policy = data.aws_iam_policy_document.edge_ec2_assume_role.json
}

resource "aws_iam_role_policy" "robotics_edge_custom" {
  name = "RoboticsEdgeDataPlaneAccess"
  role = aws_iam_role.robotics_edge.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "TelemetryPutObject"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
        ]
        Resource = "${var.telemetry_bucket_arn}/*"
      },
      {
        Sid    = "ModelArtifactsGetObject"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
        ]
        Resource = "${var.model_artifacts_bucket_arn}/*"
      },
      {
        Sid      = "IoTCoreDevice"
        Effect   = "Allow"
        Action   = "iot:*"
        Resource = "*"
      },
      {
        Sid      = "Greengrass"
        Effect   = "Allow"
        Action   = "greengrass:*"
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_role_policy" "greengrass_provisioning" {
  name = "GreengrassProvisioningPolicy"
  role = aws_iam_role.robotics_edge.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "GreengrassTokenExchangeIam"
        Effect = "Allow"
        Action = [
          "iam:GetRole",
          "iam:CreateRole",
          "iam:CreatePolicy",
          "iam:AttachRolePolicy",
          "iam:GetPolicy",
          "iam:PassRole",
        ]
        Resource = [
          "arn:aws:iam::*:role/GreengrassV2TokenExchangeRole",
          "arn:aws:iam::*:policy/GreengrassV2TokenExchangeRoleAccess",
        ]
      },
      {
        Sid    = "GreengrassProvisioningIot"
        Effect = "Allow"
        Action = [
          "iot:AddThingToThingGroup",
          "iot:AttachPolicy",
          "iot:AttachThingPrincipal",
          "iot:CreateKeysAndCertificate",
          "iot:CreatePolicy",
          "iot:CreateRoleAlias",
          "iot:CreateThing",
          "iot:CreateThingGroup",
          "iot:DescribeEndpoint",
          "iot:DescribeRoleAlias",
          "iot:DescribeThingGroup",
          "iot:GetPolicy",
        ]
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_role_policy" "greengrass_artifacts_access" {
  name = "GreengrassArtifactsAccess"
  role = "GreengrassV2TokenExchangeRole"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ModelArtifactsBucketRead"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:GetBucketLocation",
        ]
        Resource = [
          var.model_artifacts_bucket_arn,
          "${var.model_artifacts_bucket_arn}/*",
        ]
      },
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.robotics_edge.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "robotics_edge" {
  name = "RoboticsEdgeInstanceProfile"
  role = aws_iam_role.robotics_edge.name
}
