#!/usr/bin/env bash
# Called by Terraform null_resource.simulation_gate_image_push (local-exec).
set -euo pipefail
IMAGE="$1"
REGION="$2"
ACCOUNT="$3"
DOCKERFILE="$4"
CTX="$5"
aws ecr get-login-password --region "${REGION}" | docker login --username AWS --password-stdin "${ACCOUNT}.dkr.ecr.${REGION}.amazonaws.com"

aws ecr-public get-login-password --region us-east-1 | docker login --username AWS --password-stdin public.ecr.aws

BUILDX_NO_DEFAULT_ATTESTATIONS=1 docker buildx build \
  --platform linux/amd64 \
  --provenance=false \
  --sbom=false \
  -f "${DOCKERFILE}" \
  -t "${IMAGE}" \
  --push \
  "${CTX}"
