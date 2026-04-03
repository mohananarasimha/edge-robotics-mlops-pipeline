#!/usr/bin/env bash
# Called by Terraform null_resource.traffic_cop_image_push (local-exec).
set -euo pipefail
IMAGE="$1"
REGION="$2"
ACCOUNT="$3"
DOCKERFILE="$4"
CTX="$5"
aws ecr get-login-password --region "${REGION}" | docker login --username AWS --password-stdin "${ACCOUNT}.dkr.ecr.${REGION}.amazonaws.com"

# Base image is from Amazon ECR *Public*; anonymous pulls often get HTTP 403. Authenticate once:
# https://docs.aws.amazon.com/AmazonECR/latest/public/public-registries.html
aws ecr-public get-login-password --region us-east-1 | docker login --username AWS --password-stdin public.ecr.aws

# Lambda expects a plain Docker Image Manifest v2 (single linux/amd64 image). Docker Buildx
# with BuildKit can push an OCI Image Index that references attestation/provenance layers
# (unsupported media types) or a multi-manifest index; CreateFunction then fails with:
# "The image manifest, config or layer media type ... is not supported."
# Fix: single platform, disable provenance/SBOM attestations, push one image manifest.
BUILDX_NO_DEFAULT_ATTESTATIONS=1 docker buildx build \
  --platform linux/amd64 \
  --provenance=false \
  --sbom=false \
  -f "${DOCKERFILE}" \
  -t "${IMAGE}" \
  --push \
  "${CTX}"
