# Fleet deployment for simulated edge cores: targets thing group `simulated-fleet` (from
# module.greengrass). Terraform owns this deployment; EC2 user-data only provisions the core
# and adds the thing to the group — it does not create deployments. New/replaced instances
# reconcile to this deployment automatically once the core joins the group.
#
# Note: hashicorp/aws does not implement a Greengrass V2 deployment resource; this stack already
# publishes components via awscc_greengrassv2_component_version, so the deployment uses the
# matching Cloud Control resource awscc_greengrassv2_deployment.

resource "awscc_greengrassv2_deployment" "simulated_fleet" {
  deployment_name = "simulated-fleet-baseline"
  target_arn      = module.greengrass.simulated_fleet_thing_group_arn

  # com.robot.AiModel is NOT pinned here — thing-level OTA deployments own the live model version.
  # Pinning AiModel on both fleet + OTA caused NoAvailableComponentVersionException.
  components = {
    "com.robot.Flywheel" = {
      component_version = module.greengrass.flywheel_component_version
    }
    "com.robot.VisionSystem" = {
      component_version = var.vision_system_version
    }
  }

  deployment_policies = {
    failure_handling_policy = "ROLLBACK"
    component_update_policy = {
      timeout_in_seconds = 120
      action             = "NOTIFY_COMPONENTS"
    }
  }

  depends_on = [module.greengrass]
}
