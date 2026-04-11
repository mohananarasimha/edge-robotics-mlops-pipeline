import json
import os
import time
import urllib.parse

import boto3

COMPONENT_NAME = "com.robot.AiModel"

# OTA is driven only by approved artifacts under neo-approved/ (see S3 notification filter_prefix).
NEO_COMPILED_PREFIX = os.environ.get(
    "OTA_NEO_COMPILED_PREFIX", "sagemaker-output/neo-approved/"
)


def _artifacts_bucket_name() -> str:
    name = os.environ.get("ARTIFACTS_BUCKET_NAME")
    if not name:
        raise ValueError("ARTIFACTS_BUCKET_NAME environment variable is required")
    return name


def _greengrass_version() -> str:
    """Each semver segment must be 0..999_999_999 (Greengrass limit)."""
    t = int(time.time())
    return f"1.{t // 1_000_000}.{t % 1_000_000}"


def _build_recipe_dict(version: str, artifact_uri: str, artifact_basename: str) -> dict:
    # Do not use an f-string on the whole script — only concatenate basename so
    # {work:path} and {artifacts:path} stay literal for Greengrass.
    install_script = (
        "mkdir -p {work:path}/model_weights\n"
        "tar -xzf {artifacts:path}/"
        + artifact_basename
        + " -C {work:path}/model_weights"
    )

    return {
        "RecipeFormatVersion": "2020-01-25",
        "ComponentName": COMPONENT_NAME,
        "ComponentVersion": version,
        "Manifests": [
            {
                "Platform": {
                    "os": "linux",
                    "architecture": "aarch64",
                },
                "Lifecycle": {
                    "Install": {
                        "Script": install_script,
                        "RequiresPrivilege": True,
                    },
                    "Run": {
                        "Script": "true",
                        "RequiresPrivilege": False,
                    },
                },
                "Artifacts": [
                    {"URI": artifact_uri},
                ],
            }
        ],
    }


def lambda_handler(event, context):
    print("Received S3 event: " + json.dumps(event, default=str))

    try:
        bucket_name = _artifacts_bucket_name()
    except ValueError as exc:
        print(str(exc))
        return {"statusCode": 500, "body": json.dumps(str(exc))}

    try:
        record = event["Records"][0]
        event_bucket = record["s3"]["bucket"]["name"]
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"], encoding="utf-8")
    except (KeyError, IndexError, TypeError) as exc:
        print(f"Invalid S3 event: {exc}")
        return {"statusCode": 400, "body": json.dumps("Invalid S3 event")}

    if event_bucket != bucket_name:
        print(f"Bucket mismatch: event has {event_bucket!r}, expected ARTIFACTS_BUCKET_NAME {bucket_name!r}")
        return {"statusCode": 400, "body": json.dumps("S3 bucket does not match configured artifacts bucket")}

    if NEO_COMPILED_PREFIX not in key or not key.endswith(".tar.gz"):
        print(f"Skipping (not Neo .tar.gz under {NEO_COMPILED_PREFIX}): {key}")
        return {"statusCode": 200, "body": json.dumps("ignored")}

    artifact_uri = f"s3://{bucket_name}/{key}"
    artifact_basename = key.rstrip("/").split("/")[-1]
    version = _greengrass_version()

    print(f"OTA component {COMPONENT_NAME} version {version} from {artifact_uri}")

    recipe_dict = _build_recipe_dict(version, artifact_uri, artifact_basename)
    # Serialize to compact UTF-8 JSON; decode back to str for boto3 (API expects a string body).
    recipe_body = json.dumps(recipe_dict, separators=(",", ":"), ensure_ascii=False).encode(
        "utf-8"
    ).decode("utf-8")

    gg = boto3.client("greengrassv2")

    try:
        gg.create_component_version(inlineRecipe=recipe_body)
        print("create_component_version succeeded")
    except Exception as exc:
        print(f"create_component_version failed: {exc}")
        return {"statusCode": 500, "body": json.dumps(str(exc))}

    arn_parts = context.invoked_function_arn.split(":")
    region = arn_parts[3]
    account_id = arn_parts[4]
    thing_name = os.environ.get("IOT_THING_NAME", "Robot-Alpha-01")
    thing_arn = f"arn:aws:iot:{region}:{account_id}:thing/{thing_name}"
    deployment_name = f"Automated-OTA-{version.replace('.', '-')}"

    try:
        gg.create_deployment(
            targetArn=thing_arn,
            deploymentName=deployment_name,
            components={COMPONENT_NAME: {"componentVersion": version}},
        )
        print(f"create_deployment succeeded: {deployment_name}")
    except Exception as exc:
        print(f"create_deployment failed: {exc}")
        return {"statusCode": 500, "body": json.dumps(str(exc))}

    return {
        "statusCode": 200,
        "body": json.dumps({"version": version, "deployment": deployment_name}),
    }
