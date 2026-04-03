data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

data "archive_file" "neo_compiler_zip" {
  type        = "zip"
  output_path = "${var.lambda_build_dir}/neo_compiler.zip"
  source_file = local.neo_compiler_source_path
}
