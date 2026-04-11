# Simulation gate: container Lambda on ECR. S3 notifications are configured in root s3_model_artifacts_notifications.tf.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  # Repo root (parent of terraform-infra/) — Docker context if extended later.
  docker_build_context = abspath("${path.root}/..")

  simulation_gate_image_content_hash = sha256(join("", [
    filesha256("${path.module}/Dockerfile"),
    filesha256("${path.module}/push_image.sh"),
    filesha256("${var.assets_dir}/simulation_gate_lambda.py"),
  ]))
  simulation_gate_image_tag = substr(local.simulation_gate_image_content_hash, 0, 12)

  jobs_arn_prefix     = "${var.model_artifacts_bucket_arn}/${trimsuffix(var.neo_simulation_jobs_prefix, "/")}"
  approved_arn_prefix = "${var.model_artifacts_bucket_arn}/${trimsuffix(var.neo_approved_prefix, "/")}"
  failed_arn_prefix   = "${var.model_artifacts_bucket_arn}/${trimsuffix(var.neo_simulation_failed_prefix, "/")}"
}

resource "aws_ecr_repository" "simulation_gate" {
  name                 = "simulation-gate"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}

resource "null_resource" "simulation_gate_image_push" {
  triggers = {
    image_tag = local.simulation_gate_image_content_hash
  }

  provisioner "local-exec" {
    command     = "bash \"${path.module}/push_image.sh\" \"${aws_ecr_repository.simulation_gate.repository_url}:${local.simulation_gate_image_tag}\" \"${data.aws_region.current.name}\" \"${data.aws_caller_identity.current.account_id}\" \"${path.module}/Dockerfile\" \"${local.docker_build_context}\""
    working_dir = path.root
  }

  depends_on = [aws_ecr_repository.simulation_gate]
}

data "aws_iam_policy_document" "simulation_gate_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "simulation_gate" {
  name               = "simulation_gate_execution_role"
  assume_role_policy = data.aws_iam_policy_document.simulation_gate_assume.json
}

resource "aws_iam_role_policy_attachment" "simulation_gate_basic" {
  role       = aws_iam_role.simulation_gate.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "simulation_gate_ecr" {
  name = "SimulationGateECRPull"
  role = aws_iam_role.simulation_gate.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EcrPullSimulationGate"
        Effect = "Allow"
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability",
        ]
        Resource = aws_ecr_repository.simulation_gate.arn
      },
    ]
  })
}

resource "aws_iam_role_policy" "simulation_gate_s3" {
  name = "SimulationGateJobsReadApprovedFailedWrite"
  role = aws_iam_role.simulation_gate.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "GetPutJobsApprovedFailed"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
        ]
        Resource = [
          "${local.jobs_arn_prefix}/*",
          "${local.approved_arn_prefix}/*",
          "${local.failed_arn_prefix}/*",
        ]
      },
    ]
  })
}

resource "aws_lambda_function" "simulation_gate" {
  function_name = var.lambda_function_name
  role          = aws_iam_role.simulation_gate.arn
  package_type  = "Image"
  image_uri     = "${aws_ecr_repository.simulation_gate.repository_url}:${local.simulation_gate_image_tag}"
  memory_size   = var.lambda_memory_mb
  timeout       = var.lambda_timeout_seconds

  environment {
    variables = {
      ARTIFACTS_BUCKET_NAME        = var.model_artifacts_bucket_id
      NEO_SIMULATION_JOBS_PREFIX   = var.neo_simulation_jobs_prefix
      NEO_APPROVED_PREFIX          = var.neo_approved_prefix
      NEO_SIMULATION_FAILED_PREFIX = var.neo_simulation_failed_prefix
    }
  }

  depends_on = [
    null_resource.simulation_gate_image_push,
    aws_iam_role_policy.simulation_gate_ecr,
  ]
}
