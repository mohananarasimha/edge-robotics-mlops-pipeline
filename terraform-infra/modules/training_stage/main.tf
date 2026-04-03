# Minimal SageMaker training sandbox: execution role + train.py tarball in artifacts bucket.
# No Lambda / edge / Neo — use scripts/debug_sagemaker_training.py to submit jobs.

locals {
  sagemaker_training_source_key = "sagemaker-training/source/sourcedir.tar.gz"
}

# Use source_file (not source.content) so the tar member keeps normal file mode. Inline
# content archives often produce mode 000 (----------); in the DLC that can make train.py
# unreadable for the training user and surface as exit 127 / AlgorithmError.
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

resource "aws_iam_role_policy" "sagemaker_training_s3" {
  name = "SageMakerTrainingS3Access"
  role = aws_iam_role.sagemaker_execution_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ListBuckets"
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
        Sid    = "ObjectRW"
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
