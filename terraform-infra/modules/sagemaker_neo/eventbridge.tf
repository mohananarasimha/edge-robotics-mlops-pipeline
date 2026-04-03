resource "aws_cloudwatch_event_rule" "sagemaker_training_completed_neo" {
  name          = var.eventbridge_rule_name
  description   = var.eventbridge_rule_description
  event_pattern = local.event_pattern
}

resource "aws_cloudwatch_event_target" "neo_compiler" {
  rule      = aws_cloudwatch_event_rule.sagemaker_training_completed_neo.name
  target_id = "NeoCompilerLambda"
  arn       = aws_lambda_function.neo_compiler.arn
}

resource "aws_lambda_permission" "allow_eventbridge_neo_compiler" {
  statement_id  = "AllowEventBridgeInvokeNeoCompiler"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.neo_compiler.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.sagemaker_training_completed_neo.arn
}
