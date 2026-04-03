data "aws_iam_policy_document" "neo_compilation_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["sagemaker.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "sagemaker_neo_compilation" {
  name               = var.compilation_job_role_name
  assume_role_policy = data.aws_iam_policy_document.neo_compilation_assume.json
}

resource "aws_iam_role_policy" "neo_compilation_s3" {
  name = "NeoCompilationS3Access"
  role = aws_iam_role.sagemaker_neo_compilation.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListArtifactsBucketForTrainingOutputs"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = var.model_artifacts_bucket_arn
        Condition = {
          StringLike = {
            "s3:prefix" = ["${local.training_artifacts_prefix}/*"]
          }
        }
      },
      {
        Sid      = "ReadTrainingModelArtifacts"
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = "${var.model_artifacts_bucket_arn}/${local.training_artifacts_prefix}/*"
      },
      {
        Sid    = "ReadWriteNeoCompiledOutput"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
        ]
        Resource = "${var.model_artifacts_bucket_arn}/${local.neo_output_prefix}/*"
      },
    ]
  })
}

data "aws_iam_policy_document" "neo_lambda_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "neo_compiler_lambda" {
  name               = var.lambda_execution_role_name
  assume_role_policy = data.aws_iam_policy_document.neo_lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "neo_compiler_basic" {
  role       = aws_iam_role.neo_compiler_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "neo_compiler_inline" {
  name = "NeoCompilerSageMakerAndPassRole"
  role = aws_iam_role.neo_compiler_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DescribeTrainingJobs"
        Effect = "Allow"
        Action = [
          "sagemaker:DescribeTrainingJob",
        ]
        Resource = "*"
      },
      {
        Sid    = "CreateCompilationJobs"
        Effect = "Allow"
        Action = [
          "sagemaker:CreateCompilationJob",
        ]
        Resource = "arn:aws:sagemaker:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:compilation-job/*"
      },
      {
        Sid      = "PassNeoCompilationRoleToSageMaker"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = aws_iam_role.sagemaker_neo_compilation.arn
        Condition = {
          StringEquals = {
            "iam:PassedToService" = "sagemaker.amazonaws.com"
          }
        }
      },
    ]
  })
}
