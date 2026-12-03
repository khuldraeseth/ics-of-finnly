terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      app = var.deployment_name
    }
  }
}

data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "assume_lambda" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "assume_lambda" {
  assume_role_policy = data.aws_iam_policy_document.assume_lambda.json
}


data "aws_iam_policy_document" "assume_scheduler" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "invoke_lambda" {
  statement {
    actions = ["lambda:InvokeFunction"]

    resources = [aws_lambda_function.icsifier.arn]
  }
}

resource "aws_iam_role_policy" "scheduler_invoke_lambda" {
  role = aws_iam_role.scheduler.name

  policy = data.aws_iam_policy_document.invoke_lambda.json
}

resource "aws_iam_role" "scheduler" {
  assume_role_policy = data.aws_iam_policy_document.assume_scheduler.json
}

resource "aws_iam_role_policy_attachment" "lambda_basic_execution" {
  role       = aws_iam_role.assume_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "s3_put_policy" {
  role = aws_iam_role.assume_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:PutObject"]
      Resource = "${aws_s3_bucket.ics_bucket.arn}/*"
    }]
  })
}

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../build"
  output_path = "${path.module}/lambda.zip"

  depends_on = [terraform_data.build]
}

resource "terraform_data" "build" {
  triggers_replace = [
    filesha256("${path.module}/../src/handler.ts"),
    filesha256("${path.module}/../package.json"),
    filesha256("${path.module}/../package-lock.json"),
    filesha256("${path.module}/../tsconfig.json")
  ]

  provisioner "local-exec" {
    command     = "npm ci && npm run package"
    working_dir = "${path.module}/.."
  }
}

resource "aws_lambda_function" "icsifier" {
  function_name = "${var.deployment_name}-icsifier"
  role          = aws_iam_role.assume_lambda.arn
  runtime       = "nodejs26.x"
  handler       = "index.handler"

  timeout = 60

  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  depends_on = [
    aws_iam_role_policy_attachment.lambda_basic_execution,
    aws_iam_role_policy.s3_put_policy
  ]

  environment {
    variables = {
      BUCKET_NAME  = aws_s3_bucket.ics_bucket.bucket
      OBJECT_NAME  = var.object_name
      CALENDAR_URL = var.calendar_url
      TIME_ZONE    = var.time_zone
    }
  }
}

resource "aws_lambda_invocation" "initial_invoke" {
  function_name = aws_lambda_function.icsifier.function_name
  input         = jsonencode({})
}

resource "aws_s3_bucket" "ics_bucket" {
  bucket_namespace = "account-regional"
  bucket_prefix    = "ics"
  force_destroy    = true
}

data "aws_iam_policy_document" "public_access" {
  statement {
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.ics_bucket.arn}/*"]
  }
}

resource "aws_s3_bucket_policy" "public_access" {
  bucket = aws_s3_bucket.ics_bucket.id
  policy = data.aws_iam_policy_document.public_access.json
}

resource "aws_s3_bucket_public_access_block" "no_block_public_access" {
  bucket = aws_s3_bucket.ics_bucket.id

  # provider docs say this defaults to false
  # seems like it actually defaults to true
  block_public_policy = false
}

resource "aws_scheduler_schedule" "schedule" {
  target {
    arn      = aws_lambda_function.icsifier.arn
    role_arn = aws_iam_role.scheduler.arn
  }

  schedule_expression = "rate(1 day)"

  flexible_time_window {
    mode                      = "FLEXIBLE"
    maximum_window_in_minutes = 240
  }
}

output "ics_url" {
  value = "https://${aws_s3_bucket.ics_bucket.bucket_regional_domain_name}/${var.object_name}"
}
