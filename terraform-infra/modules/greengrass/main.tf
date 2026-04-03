locals {
  # Single source of truth for Flywheel semver (recipe + root fleet deployment).
  flywheel_component_version = "1.0.6"
}

resource "aws_iot_thing_group" "simulated_fleet" {
  name = "simulated-fleet"
}

resource "aws_s3_object" "flywheel_artifact" {
  bucket = var.model_artifacts_bucket_id
  key    = "artifacts/edge_flywheel.py"
  source = "${var.assets_dir}/edge_flywheel.py"
  etag   = filemd5("${var.assets_dir}/edge_flywheel.py")
}

resource "aws_s3_object" "vision_system_artifact" {
  bucket = var.model_artifacts_bucket_id
  key    = "artifacts/robot_vision.py"
  source = "${var.assets_dir}/robot_vision.py"
  etag   = filemd5("${var.assets_dir}/robot_vision.py")
}

# Greengrass validates artifact URIs at create time; object must exist before component version.
data "archive_file" "neo_compiled_model_placeholder" {
  type        = "tar.gz"
  output_path = "${path.root}/build/greengrass/neo-compiled-model-placeholder.tar.gz"
  source_file = abspath("${var.assets_dir}/neo_compiled_placeholder.txt")
}

resource "aws_s3_object" "neo_compiled_model_placeholder" {
  bucket = var.model_artifacts_bucket_id
  key    = "sagemaker-output/neo-compiled/model.tar.gz"
  source = data.archive_file.neo_compiled_model_placeholder.output_path
  etag   = data.archive_file.neo_compiled_model_placeholder.output_md5
}

resource "awscc_greengrassv2_component_version" "flywheel" {
  inline_recipe = <<-EOF
    RecipeFormatVersion: "2020-01-25"
    ComponentName: com.robot.Flywheel
    ComponentVersion: "${local.flywheel_component_version}"
    Manifests:
      - Platform:
          os: linux
          architecture: aarch64
        Lifecycle:
          Install:
            Script: "TMPDIR=/opt/robot_venv /opt/robot_venv/bin/python3 -m pip install --no-cache-dir torch torchvision ultralytics boto3 --index-url https://download.pytorch.org/whl/cpu --extra-index-url https://pypi.org/simple"
            RequiresPrivilege: true
          Run:
            Script: "TELEMETRY_BUCKET=${var.telemetry_bucket_id} /opt/robot_venv/bin/python3 {artifacts:path}/edge_flywheel.py"
            RequiresPrivilege: true
        Artifacts:
          - URI: s3://${var.model_artifacts_bucket_id}/${aws_s3_object.flywheel_artifact.key}
  EOF

  tags = {
    Project   = "Robotics-MLOps"
    ManagedBy = "Terraform"
  }

  depends_on = [aws_s3_object.flywheel_artifact]
}

# Baseline com.robot.AiModel artifact for first install / OTA pipeline; fleet deployment does not pin this component.
resource "awscc_greengrassv2_component_version" "ai_model_baseline" {
  inline_recipe = <<-EOF
    RecipeFormatVersion: "2020-01-25"
    ComponentName: com.robot.AiModel
    ComponentVersion: "${var.ai_model_baseline_version}"
    Manifests:
      - Platform:
          os: linux
          architecture: aarch64
        Lifecycle:
          Install:
            Script: "mkdir -p {work:path}/model_weights && tar -xzf {artifacts:path}/model.tar.gz -C {work:path}/model_weights"
            RequiresPrivilege: true
          Run:
            Script: "true"
            RequiresPrivilege: false
        Artifacts:
          - URI: s3://${var.model_artifacts_bucket_id}/${aws_s3_object.neo_compiled_model_placeholder.key}
  EOF

  tags = {
    Project   = "Robotics-MLOps"
    ManagedBy = "Terraform"
  }

  depends_on = [aws_s3_object.neo_compiled_model_placeholder]
}

resource "awscc_greengrassv2_component_version" "vision_system" {
  inline_recipe = <<-EOF
    RecipeFormatVersion: "2020-01-25"
    ComponentName: com.robot.VisionSystem
    ComponentVersion: "${var.vision_system_version}"
    Manifests:
      - Platform:
          os: linux
          architecture: aarch64
        Lifecycle:
          Install:
            Script: "TMPDIR=/opt/robot_venv /opt/robot_venv/bin/python3 -m pip install --no-cache-dir torch torchvision ultralytics boto3 --index-url https://download.pytorch.org/whl/cpu --extra-index-url https://pypi.org/simple"
            RequiresPrivilege: true
          Run:
            Script: "/opt/robot_venv/bin/python3 {artifacts:path}/robot_vision.py"
            RequiresPrivilege: true
        Artifacts:
          - URI: s3://${var.model_artifacts_bucket_id}/${aws_s3_object.vision_system_artifact.key}
  EOF

  tags = {
    Project   = "Robotics-MLOps"
    ManagedBy = "Terraform"
  }

  depends_on = [aws_s3_object.vision_system_artifact]
}
