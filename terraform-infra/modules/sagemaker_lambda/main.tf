# TrafficCop: Lambda container image (ECR + docker build/push).
#
# Zip + Lambda layer was abandoned: the SageMaker SDK and dependencies exceed AWS
# PublishLayerVersion's ~70MB payload limit. The container image path keeps the same
# SDK-based training launch (lambda_handler.py, sagemaker_training_launch.py, train.py).

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  sagemaker_training_source_key = "sagemaker-training/source/sourcedir.tar.gz"

  # Immutable tag so image_uri changes when image sources or push_image.sh change (rebuild + Lambda update).
  traffic_cop_image_content_hash = sha256(join("", [
    filesha256("${path.module}/Dockerfile"),
    filesha256("${path.module}/push_image.sh"),
    filesha256("${path.root}/scripts/requirements-sagemaker-launcher.txt"),
    filesha256("${var.assets_dir}/lambda_handler.py"),
    filesha256("${var.assets_dir}/sagemaker_training_launch.py"),
    filesha256("${var.assets_dir}/train.py"),
  ]))
  traffic_cop_image_tag = substr(local.traffic_cop_image_content_hash, 0, 12)
}

# train.py tarball for boto3 fallback / HyperParameters documentation
data "archive_file" "sagemaker_training_source" {
  type        = "tar.gz"
  output_path = "${var.lambda_build_dir}/sagemaker_training_source.tar.gz"
  source_file = abspath("${var.assets_dir}/train.py")
}

resource "aws_s3_object" "sagemaker_training_source" {
  bucket = var.model_artifacts_bucket_id
  key    = local.sagemaker_training_source_key
  source = data.archive_file.sagemaker_training_source.output_path
  etag   = data.archive_file.sagemaker_training_source.output_md5
}

resource "aws_ecr_repository" "traffic_cop" {
  name                 = "traffic-cop"
  image_tag_mutability = "MUTABLE"
  force_delete         = true
}

# Build context = Terraform root (parent of assets/, scripts/). Requires Docker + AWS CLI.
# Image push uses buildx with attestations off so ECR holds a single linux/amd64 Docker v2
# manifest; default BuildKit attestations/OCI indexes are rejected by Lambda CreateFunction.
resource "null_resource" "traffic_cop_image_push" {
  triggers = {
    image_tag = local.traffic_cop_image_tag
  }

  provisioner "local-exec" {
    command     = "bash \"${path.module}/push_image.sh\" \"${aws_ecr_repository.traffic_cop.repository_url}:${local.traffic_cop_image_tag}\" \"${data.aws_region.current.name}\" \"${data.aws_caller_identity.current.account_id}\" \"${path.module}/Dockerfile\" \"${path.root}\""
    working_dir = path.root
  }

  depends_on = [aws_ecr_repository.traffic_cop]
}

data "aws_iam_policy_document" "sagemaker_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["sagemaker.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "sagemaker_execution_role" {
  name               = "sagemaker_execution_role"
  assume_role_policy = data.aws_iam_policy_document.sagemaker_assume.json
}

resource "aws_iam_role_policy_attachment" "sagemaker_full_access" {
  role       = aws_iam_role.sagemaker_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSageMakerFullAccess"
}

resource "aws_iam_role_policy" "sagemaker_flywheel_s3" {
  name = "SageMakerFlywheelS3Access"
  role = aws_iam_role.sagemaker_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ListTelemetryAndArtifactsBuckets"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
        ]
        Resource = [
          var.telemetry_bucket_arn,
          var.model_artifacts_bucket_arn,
        ]
      },
      {
        Sid    = "ObjectRWTelemetryAndArtifacts"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
        ]
        Resource = [
          "${var.telemetry_bucket_arn}/*",
          "${var.model_artifacts_bucket_arn}/*",
        ]
      },
    ]
  })
}

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "lambda_execution_role" {
  name               = "lambda_execution_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.lambda_execution_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda_ecr_pull_traffic_cop" {
  name = "LambdaECRPullTrafficCopImage"
  role = aws_iam_role.lambda_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EcrPullTrafficCop"
        Effect = "Allow"
        Action = [
          "ecr:GetDownloadUrlForLayer",
          "ecr:BatchGetImage",
          "ecr:BatchCheckLayerAvailability",
        ]
        Resource = aws_ecr_repository.traffic_cop.arn
      },
    ]
  })
}

resource "aws_iam_role_policy" "lambda_sagemaker_training" {
  name = "LambdaTriggerSageMakerTraining"
  role = aws_iam_role.lambda_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "CreateTrainingJobs"
        Effect = "Allow"
        Action = [
          "sagemaker:CreateTrainingJob",
        ]
        Resource = "arn:aws:sagemaker:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:training-job/*"
      },
      {
        Sid      = "PassSageMakerExecutionRole"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = aws_iam_role.sagemaker_execution_role.arn
      },
    ]
  })
}

# SageMaker Python SDK uploads the estimator source bundle to code_location (see
# assets/sagemaker_training_launch.py: sagemaker-training/sdk-upload/). Without s3:PutObject here,
# submit fails with AccessDenied and TrafficCop falls back to boto3 CreateTrainingJob.
resource "aws_iam_role_policy" "lambda_artifacts_sdk_upload" {
  name = "LambdaArtifactsSdkUpload"
  role = aws_iam_role.lambda_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ListSdkUploadPrefix"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
        ]
        Resource = var.model_artifacts_bucket_arn
        Condition = {
          StringLike = {
            "s3:prefix" = [
              "sagemaker-training/sdk-upload",
              "sagemaker-training/sdk-upload/*",
            ]
          }
        }
      },
      {
        Sid    = "SdkUploadObjectRW"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
        ]
        Resource = "${var.model_artifacts_bucket_arn}/sagemaker-training/sdk-upload/*"
      },
    ]
  })
}

resource "aws_iam_role_policy" "lambda_telemetry_inbox_archive" {
  name = "LambdaTelemetryInboxArchive"
  role = aws_iam_role.lambda_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ListTelemetryPrefixes"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
        ]
        Resource = var.telemetry_bucket_arn
      },
      {
        Sid    = "InboxArchiveObjectRW"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
        ]
        Resource = "${var.telemetry_bucket_arn}/telemetry/*"
      },
    ]
  })
}

resource "aws_lambda_function" "traffic_cop" {
  function_name = "TrafficCop"
  role          = aws_iam_role.lambda_execution_role.arn
  package_type  = "Image"
  image_uri     = "${aws_ecr_repository.traffic_cop.repository_url}:${local.traffic_cop_image_tag}"
  timeout       = 120
  memory_size   = 512

  environment {
    variables = {
      SAGEMAKER_ROLE_ARN            = aws_iam_role.sagemaker_execution_role.arn
      ARTIFACTS_BUCKET              = var.model_artifacts_bucket_id
      ARTIFACTS_BUCKET_NAME         = var.model_artifacts_bucket_id
      TELEMETRY_BUCKET_NAME         = var.telemetry_bucket_id
      SAGEMAKER_SUBMIT_S3_URI       = "s3://${var.model_artifacts_bucket_id}/${local.sagemaker_training_source_key}"
      SAGEMAKER_INSTANCE_TYPE       = "ml.m5.xlarge"
      ENABLE_MANAGED_SPOT_TRAINING  = "false"
      SAGEMAKER_MAX_RUNTIME_SECONDS = "900"
      SAGEMAKER_MAX_WAIT_SECONDS    = "1200"
      USE_SAGEMAKER_SDK             = "true"
    }
  }

  depends_on = [
    aws_s3_object.sagemaker_training_source,
    null_resource.traffic_cop_image_push,
    aws_iam_role_policy.lambda_ecr_pull_traffic_cop,
  ]
}

resource "aws_lambda_permission" "s3_invoke_traffic_cop" {
  statement_id  = "AllowExecutionFromTelemetryBucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.traffic_cop.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = var.telemetry_bucket_arn
}

resource "aws_s3_bucket_notification" "telemetry_inbox_to_traffic_cop" {
  bucket = var.telemetry_bucket_id

  lambda_function {
    lambda_function_arn = aws_lambda_function.traffic_cop.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = "telemetry/inbox/"
  }

  depends_on = [aws_lambda_permission.s3_invoke_traffic_cop]
}
