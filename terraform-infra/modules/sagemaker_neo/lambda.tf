resource "aws_lambda_function" "neo_compiler" {
  function_name    = var.lambda_function_name
  role             = aws_iam_role.neo_compiler_lambda.arn
  handler          = "neo_compiler.lambda_handler"
  runtime          = var.lambda_runtime
  filename         = data.archive_file.neo_compiler_zip.output_path
  source_code_hash = data.archive_file.neo_compiler_zip.output_base64sha256
  timeout          = var.lambda_timeout_seconds
  memory_size      = var.lambda_memory_size

  environment {
    variables = {
      NEO_COMPILATION_ROLE_ARN            = aws_iam_role.sagemaker_neo_compilation.arn
      ARTIFACTS_BUCKET_NAME               = var.model_artifacts_bucket_id
      NEO_OUTPUT_S3_URI                   = local.neo_output_s3_uri
      NEO_DATA_INPUT_CONFIG               = var.neo_data_input_config
      NEO_PYTORCH_FRAMEWORK_VERSION       = var.neo_pytorch_framework_version
      NEO_COMPILATION_MAX_RUNTIME_SECONDS = tostring(var.compilation_max_runtime_seconds)
    }
  }

  depends_on = [
    aws_iam_role_policy_attachment.neo_compiler_basic,
  ]
}
