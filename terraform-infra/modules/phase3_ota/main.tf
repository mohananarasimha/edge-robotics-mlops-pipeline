data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  greengrass_tes_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${var.greengrass_token_exchange_role_name}"
  baseline_ai_model_path  = var.baseline_ai_model_source
}

data "aws_iam_policy_document" "greengrass_service_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["greengrass.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:greengrass:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:*"]
    }
  }
}

resource "aws_iam_role" "greengrass_v2_service" {
  name               = "GreengrassV2ServiceRole"
  assume_role_policy = data.aws_iam_policy_document.greengrass_service_assume.json
}

resource "aws_iam_role_policy_attachment" "greengrass_v2_service_access" {
  role       = aws_iam_role.greengrass_v2_service.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGreengrassResourceAccessRolePolicy"
}

resource "null_resource" "greengrass_v2_service_role_association" {
  triggers = {
    role_arn = aws_iam_role.greengrass_v2_service.arn
    region   = data.aws_region.current.name
  }

  provisioner "local-exec" {
    command = "aws greengrassv2 associate-service-role-to-account --role-arn '${self.triggers.role_arn}' --region '${self.triggers.region}'"
  }

  provisioner "local-exec" {
    when    = destroy
    command = "aws greengrassv2 disassociate-service-role-from-account --region '${self.triggers.region}' || true"
  }

  depends_on = [aws_iam_role_policy_attachment.greengrass_v2_service_access]
}

resource "aws_iam_role_policy" "greengrass_tes_ota_artifacts_read" {
  name = "GreengrassOtaArtifactsRead"
  role = var.greengrass_token_exchange_role_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ListArtifactsBucket"
        Effect = "Allow"
        Action = [
          "s3:ListBucket",
        ]
        Resource = var.model_artifacts_bucket_arn
      },
      {
        Sid    = "GetArtifactsObjects"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
        ]
        Resource = "${var.model_artifacts_bucket_arn}/*"
      },
    ]
  })
}

data "archive_file" "ota_deployer_zip" {
  type        = "zip"
  output_path = "${var.lambda_build_dir}/ota_deployer.zip"
  source_file = "${var.assets_dir}/ota_deployer.py"
}

data "aws_iam_policy_document" "ota_deployer_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "ota_deployer" {
  name               = "ota_deployer_execution_role"
  assume_role_policy = data.aws_iam_policy_document.ota_deployer_assume.json
}

resource "aws_iam_role_policy_attachment" "ota_deployer_basic" {
  role       = aws_iam_role.ota_deployer.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "ota_deployer_inline" {
  name = "OtaDeployerGreengrassS3"
  role = aws_iam_role.ota_deployer.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "ArtifactsBucketRead"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:ListBucket",
        ]
        Resource = [
          var.model_artifacts_bucket_arn,
          "${var.model_artifacts_bucket_arn}/*",
        ]
      },
      {
        Sid    = "GreengrassOta"
        Effect = "Allow"
        Action = [
          "greengrass:CreateComponentVersion",
          "greengrass:CreateDeployment",
        ]
        Resource = "*"
      },
      {
        Sid    = "IotForGreengrassDeployment"
        Effect = "Allow"
        Action = [
          "iot:CancelJob",
          "iot:CreateJob",
          "iot:DeleteThingShadow",
          "iot:DescribeJob",
          "iot:DescribeThing",
          "iot:DescribeThingGroup",
          "iot:GetThingShadow",
          "iot:UpdateJob",
          "iot:UpdateThingShadow",
        ]
        Resource = "*"
      },
      {
        Sid    = "PassGreengrassRoles"
        Effect = "Allow"
        Action = [
          "iam:PassRole",
        ]
        Resource = [
          local.greengrass_tes_role_arn,
          aws_iam_role.greengrass_v2_service.arn,
        ]
      },
    ]
  })
}

resource "aws_lambda_function" "ota_deployer" {
  filename         = data.archive_file.ota_deployer_zip.output_path
  function_name    = "ota_deployer"
  role             = aws_iam_role.ota_deployer.arn
  handler          = "ota_deployer.lambda_handler"
  runtime          = "python3.11"
  source_code_hash = data.archive_file.ota_deployer_zip.output_base64sha256
  timeout          = 60

  environment {
    variables = {
      ARTIFACTS_BUCKET_NAME   = var.model_artifacts_bucket_id
      IOT_THING_NAME          = "Robot-Alpha-01"
      OTA_NEO_COMPILED_PREFIX = var.ota_s3_filter_prefix
    }
  }
}

resource "aws_lambda_permission" "s3_invoke_ota_deployer" {
  count = var.enable_s3_direct_ota_trigger ? 1 : 0

  statement_id  = "AllowExecutionFromArtifactsBucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ota_deployer.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = var.model_artifacts_bucket_arn
}

resource "aws_s3_bucket_notification" "model_artifacts_ota" {
  count = var.enable_s3_direct_ota_trigger ? 1 : 0

  bucket = var.model_artifacts_bucket_id

  lambda_function {
    lambda_function_arn = aws_lambda_function.ota_deployer.arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = var.ota_s3_filter_prefix
    filter_suffix       = ".tar.gz"
  }

  depends_on = [aws_lambda_permission.s3_invoke_ota_deployer]
}

# Upload after S3 can invoke ota_deployer (same prefix neo-compiled/ + .tar.gz). Triggers OTA on fresh buckets.
# When enable_s3_direct_ota_trigger is false, root main.tf uploads the baseline after simulation_gate wiring exists.
resource "aws_s3_object" "baseline_ai_model" {
  count = var.enable_baseline_ai_model_ota_trigger && var.manage_baseline_model_object_in_phase3 && var.enable_s3_direct_ota_trigger ? 1 : 0

  bucket = var.model_artifacts_bucket_id
  key    = "sagemaker-output/neo-compiled/model.tar.gz"
  source = local.baseline_ai_model_path
  etag   = filemd5(local.baseline_ai_model_path)

  depends_on = [
    aws_lambda_permission.s3_invoke_ota_deployer[0],
    aws_s3_bucket_notification.model_artifacts_ota[0],
  ]
}
