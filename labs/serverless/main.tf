# Serverless health checker: EventBridge -> Lambda -> SNS email.
terraform {
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 5.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.4" }
  }
}

provider "aws" {
  region = "ap-south-1"
}

variable "health_url" {
  description = "Like http://1.2.3.4/health"
  type        = string
}

variable "email" {
  description = "Where alerts go"
  type        = string
}

data "archive_file" "code" {
  type        = "zip"
  source_file = "${path.module}/checker.py"
  output_path = "${path.module}/checker.zip"
}

resource "aws_sns_topic" "alerts" {
  name = "linkup-checker"
}

resource "aws_sns_topic_subscription" "me" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.email
}

resource "aws_iam_role" "checker" {
  name = "linkup-checker"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_cloudwatch_log_group" "checker" {
  name              = "/aws/lambda/linkup-checker"
  retention_in_days = 7
}

# Least privilege: write its own logs and publish to one topic. Nothing else.
resource "aws_iam_role_policy" "checker" {
  name = "logs-and-alerts"
  role = aws_iam_role.checker.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.checker.arn}:*"
      },
      {
        Effect   = "Allow"
        Action   = "sns:Publish"
        Resource = aws_sns_topic.alerts.arn
      },
    ]
  })
}

resource "aws_lambda_function" "checker" {
  function_name    = "linkup-checker"
  role             = aws_iam_role.checker.arn
  runtime          = "python3.13"
  handler          = "checker.handler"
  filename         = data.archive_file.code.output_path
  source_code_hash = data.archive_file.code.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      HEALTH_URL = var.health_url
      TOPIC_ARN  = aws_sns_topic.alerts.arn
    }
  }

  depends_on = [aws_iam_role_policy.checker]
}

resource "aws_cloudwatch_event_rule" "every_5_min" {
  name                = "linkup-checker"
  schedule_expression = "rate(5 minutes)"
}

resource "aws_cloudwatch_event_target" "checker" {
  rule = aws_cloudwatch_event_rule.every_5_min.name
  arn  = aws_lambda_function.checker.arn
}

resource "aws_lambda_permission" "events" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.checker.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.every_5_min.arn
}
