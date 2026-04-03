# `sagemaker_lambda` (TrafficCop)

TrafficCop is deployed as a **Lambda container image** (not zip + layer).

The SageMaker Python SDK dependency set is too large for an in-line **Lambda layer** zip
(`PublishLayerVersion` rejects uploads above ~70MB). A container image carries the same
runtime code (`lambda_handler.py`, `sagemaker_training_launch.py`, `train.py`) and SDK
install without that limit.

Terraform creates an **ECR** repository, runs `docker build` / `docker push` via
`null_resource`, and sets `aws_lambda_function.package_type = "Image"`.

Prerequisites on the machine running `terraform apply`: **Docker**, **AWS CLI v2**, and IAM
permission to push to your **private** ECR repository and to use **`ecr-public:GetAuthorizationToken`**
(so `aws ecr-public get-login-password` can authenticate **public.ecr.aws**; without it, `docker build`
often fails with **403** when pulling `public.ecr.aws/lambda/python`).
