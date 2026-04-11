# Full robotics edge ingestion pipeline: network, storage, IoT telemetry, edge IAM,
# Greengrass components, TrafficCop + SageMaker, Neo, OTA, edge compute.

module "network" {
  source = "./modules/network"

  vpc_cidr           = var.vpc_cidr
  public_subnet_cidr = var.public_subnet_cidr
}

module "storage" {
  source = "./modules/storage"

  enable_baseline_yolov8_upload = var.enable_baseline_yolov8_upload
  baseline_yolov8_local_path    = var.baseline_yolov8_local_path
  baseline_model_s3_key         = var.baseline_model_s3_key
}

module "telemetry_iot" {
  source = "./modules/telemetry_iot"
}

module "iam_edge" {
  source = "./modules/iam_edge"

  telemetry_bucket_arn       = module.storage.telemetry_bucket_arn
  model_artifacts_bucket_arn = module.storage.model_artifacts_bucket_arn

  depends_on = [module.storage]
}

module "greengrass" {
  source = "./modules/greengrass"

  assets_dir                = local.assets_dir
  telemetry_bucket_id       = module.storage.telemetry_bucket_id
  model_artifacts_bucket_id = module.storage.model_artifacts_bucket_id
  vision_system_version     = var.vision_system_version
  ai_model_baseline_version = var.ai_model_baseline_version

  depends_on = [module.storage]
}

module "sagemaker_lambda" {
  source = "./modules/sagemaker_lambda"

  assets_dir                 = local.assets_dir
  lambda_build_dir           = local.lambda_build_dir
  telemetry_bucket_arn       = module.storage.telemetry_bucket_arn
  telemetry_bucket_id        = module.storage.telemetry_bucket_id
  model_artifacts_bucket_arn = module.storage.model_artifacts_bucket_arn
  model_artifacts_bucket_id  = module.storage.model_artifacts_bucket_id

  depends_on = [module.storage]
}

module "sagemaker_neo" {
  source = "./modules/sagemaker_neo"

  assets_dir                 = local.assets_dir
  lambda_build_dir           = local.lambda_build_dir
  model_artifacts_bucket_id  = module.storage.model_artifacts_bucket_id
  model_artifacts_bucket_arn = module.storage.model_artifacts_bucket_arn

  depends_on = [module.storage]
}

locals {
  # OTA S3 notifications are in s3_model_artifacts_notifications.tf (neo-approved/ only).
  ota_baseline_upload_via_root = true
}

module "phase3_ota" {
  source = "./modules/phase3_ota"

  assets_dir                             = local.assets_dir
  lambda_build_dir                       = local.lambda_build_dir
  model_artifacts_bucket_id              = module.storage.model_artifacts_bucket_id
  model_artifacts_bucket_arn             = module.storage.model_artifacts_bucket_arn
  greengrass_token_exchange_role_name    = var.greengrass_token_exchange_role_name
  ota_s3_filter_prefix                   = var.ota_s3_filter_prefix
  enable_s3_direct_ota_trigger           = false
  enable_baseline_ai_model_ota_trigger   = var.enable_baseline_ai_model_ota_trigger
  baseline_ai_model_source               = var.baseline_ai_model_source
  manage_baseline_model_object_in_phase3 = var.manage_baseline_model_object_in_phase3

  depends_on = [module.storage]
}

module "simulation_gate" {
  source = "./modules/simulation_gate"

  assets_dir                   = local.assets_dir
  model_artifacts_bucket_id    = module.storage.model_artifacts_bucket_id
  model_artifacts_bucket_arn   = module.storage.model_artifacts_bucket_arn
  neo_simulation_jobs_prefix   = var.neo_simulation_jobs_prefix
  neo_approved_prefix          = var.ota_s3_filter_prefix
  neo_simulation_failed_prefix = var.neo_simulation_failed_prefix

  depends_on = [module.storage]
}

# Baseline under neo-approved/ (outside neo-compiled/jobs/) so OTA notification fires.
resource "aws_s3_object" "baseline_ai_model" {
  count = var.enable_baseline_ai_model_ota_trigger && var.manage_baseline_model_object_in_phase3 && local.ota_baseline_upload_via_root ? 1 : 0

  bucket = module.storage.model_artifacts_bucket_id
  key    = "sagemaker-output/neo-approved/model.tar.gz"
  source = var.baseline_ai_model_source
  etag   = filemd5(var.baseline_ai_model_source)

  depends_on = [
    module.simulation_gate,
    module.phase3_ota,
    aws_s3_bucket_notification.model_artifacts_lambda_triggers,
  ]
}

module "compute" {
  source = "./modules/compute"

  assets_dir                  = local.assets_dir
  subnet_id                   = module.network.public_subnet_id
  security_group_id           = module.network.edge_security_group_id
  iam_instance_profile_name   = module.iam_edge.instance_profile_name
  model_artifacts_bucket_id   = module.storage.model_artifacts_bucket_id
  aws_region                  = var.aws_region
  instance_type               = var.edge_instance_type
  greengrass_core_thing_name  = var.greengrass_core_thing_name
  greengrass_thing_group_name = module.greengrass.simulated_fleet_thing_group_name

  depends_on = [module.network, module.iam_edge, module.storage, module.greengrass]
}
