# Minimal image: only the handler (stdlib + boto3 in Lambda runtime). No torch/ultralytics.
# Build context = repository root (parent of terraform-infra/).
FROM public.ecr.aws/lambda/python:3.11

COPY terraform-infra/assets/simulation_gate_lambda.py /var/task/

CMD ["simulation_gate_lambda.lambda_handler"]
