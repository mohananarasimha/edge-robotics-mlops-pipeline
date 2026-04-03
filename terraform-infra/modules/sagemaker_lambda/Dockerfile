# TrafficCop Lambda container image.
#
# The full SageMaker Python SDK and its dependency tree exceed AWS Lambda's direct
# PublishLayerVersion upload limit (~70MB for the layer zip). Packaging TrafficCop as a
# container image avoids that cap while keeping the same handler code and SDK-based launch
# path (lambda_handler.py + sagemaker_training_launch.py + train.py).
#
# Build context must be the Terraform root (terraform-infra/), e.g.:
#   docker build --platform linux/amd64 -f modules/sagemaker_lambda/Dockerfile .

FROM public.ecr.aws/lambda/python:3.11

COPY scripts/requirements-sagemaker-launcher.txt /tmp/requirements.txt
# Lambda base image has no C toolchain; pip must use manylinux wheels. Without this,
# numpy can resolve to an sdist and Meson fails (no cc/gcc).
RUN pip install --upgrade pip setuptools wheel && \
    pip install --no-cache-dir --only-binary=numpy "numpy>=1.26.4,<3" && \
    pip install --no-cache-dir --prefer-binary -r /tmp/requirements.txt

COPY assets/lambda_handler.py ${LAMBDA_TASK_ROOT}/
COPY assets/sagemaker_training_launch.py ${LAMBDA_TASK_ROOT}/
COPY assets/train.py ${LAMBDA_TASK_ROOT}/

CMD [ "lambda_handler.lambda_handler" ]
