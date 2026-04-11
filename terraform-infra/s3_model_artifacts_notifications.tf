# Single notification configuration for the model artifacts bucket: jobs -> simulation_gate, neo-approved -> ota_deployer.

resource "aws_lambda_permission" "s3_invoke_simulation_gate" {
  statement_id  = "AllowExecutionFromArtifactsBucketNeoCompiledJobs"
  action        = "lambda:InvokeFunction"
  function_name = module.simulation_gate.simulation_gate_lambda_name
  principal     = "s3.amazonaws.com"
  source_arn    = module.storage.model_artifacts_bucket_arn
}

resource "aws_lambda_permission" "s3_invoke_ota_deployer" {
  statement_id  = "AllowExecutionFromArtifactsBucketNeoApproved"
  action        = "lambda:InvokeFunction"
  function_name = module.phase3_ota.ota_deployer_function_name
  principal     = "s3.amazonaws.com"
  source_arn    = module.storage.model_artifacts_bucket_arn
}

resource "aws_s3_bucket_notification" "model_artifacts_lambda_triggers" {
  bucket = module.storage.model_artifacts_bucket_id

  lambda_function {
    lambda_function_arn = module.simulation_gate.simulation_gate_lambda_arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = var.neo_simulation_jobs_prefix
    filter_suffix       = ".tar.gz"
  }

  lambda_function {
    lambda_function_arn = module.phase3_ota.ota_deployer_function_arn
    events              = ["s3:ObjectCreated:*"]
    filter_prefix       = var.ota_s3_filter_prefix
    filter_suffix       = ".tar.gz"
  }

  depends_on = [
    aws_lambda_permission.s3_invoke_simulation_gate,
    aws_lambda_permission.s3_invoke_ota_deployer,
  ]
}
