locals {
  neo_compiler_source_path = coalesce(
    var.neo_compiler_source_file,
    "${var.assets_dir}/neo_compiler.py",
  )

  training_artifacts_prefix = trimsuffix(var.sagemaker_artifacts_key_prefix, "/")
  neo_output_prefix         = trimsuffix(var.neo_compiled_key_prefix, "/")

  neo_output_s3_uri = "s3://${var.model_artifacts_bucket_id}/${local.neo_output_prefix}"

  default_event_pattern = jsonencode({
    source      = ["aws.sagemaker"]
    detail-type = ["SageMaker Training Job State Change"]
    detail = {
      TrainingJobStatus = ["Completed"]
    }
  })

  event_pattern = coalesce(var.eventbridge_event_pattern, local.default_event_pattern)
}
