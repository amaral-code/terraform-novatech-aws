data "aws_caller_identity" "atual" {}
data "aws_partition" "atual" {}

locals {
  nome   = "${var.prefixo}-ingestao-salesforce"
  p      = data.aws_partition.atual.partition
  bronze = "arn:${local.p}:s3:::${var.buckets.bronze}"
  apoio  = "arn:${local.p}:s3:::${var.buckets.apoio}"
}

# Nasce vazio: quem tem a credencial do Salesforce grava no console, e ela nunca passa pelo Terraform.
resource "aws_secretsmanager_secret" "salesforce" {
  name                    = "${local.nome}/credencial"
  description             = "consumer_key, consumer_secret e domain do aplicativo do Salesforce"
  recovery_window_in_days = 0
}

# Nome padrão /aws/lambda/<função>: a Lambda escreve aqui sem configurar nada, e a retenção fica nossa.
resource "aws_cloudwatch_log_group" "funcao" {
  name              = "/aws/lambda/${local.nome}"
  retention_in_days = var.dias_de_registro
}

resource "aws_sqs_queue" "falhas" {
  name                      = "${local.nome}-falhas"
  sqs_managed_sse_enabled   = true
  message_retention_seconds = 1209600 # 14 dias: o máximo, para dar tempo de reprocessar
}

data "aws_iam_policy_document" "confia_lambda" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "funcao" {
  statement {
    sid       = "GravarDados"
    actions   = ["s3:PutObject"]
    resources = ["${local.bronze}/salesforce/*"]
  }
  statement {
    sid       = "LerEGravarMarca"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${local.apoio}/estado/ingestao/*"]
  }
  # sem isto, a marca que ainda não existe responde 403 em vez de 404
  statement {
    sid       = "SaberSeAMarcaExiste"
    actions   = ["s3:ListBucket"]
    resources = [local.apoio]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["estado/ingestao/*"]
    }
  }
  statement {
    sid       = "LerCredencial"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.salesforce.arn]
  }
  statement {
    sid       = "Registrar"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.funcao.arn}:*"]
  }
  statement {
    sid       = "AvisarFalha"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.falhas.arn]
  }
}

resource "aws_iam_role" "funcao" {
  name               = local.nome
  assume_role_policy = data.aws_iam_policy_document.confia_lambda.json
}

resource "aws_iam_role_policy" "funcao" {
  name   = "ingestao"
  role   = aws_iam_role.funcao.id
  policy = data.aws_iam_policy_document.funcao.json
}

resource "aws_lambda_function" "ingestao" {
  function_name    = local.nome
  role             = aws_iam_role.funcao.arn
  runtime          = "python3.13"
  architectures    = ["x86_64"]
  handler          = var.handler
  filename         = var.pacote
  source_code_hash = filebase64sha256(var.pacote)
  memory_size      = 512
  timeout          = 600
  environment {
    variables = {
      BALDE_BRONZE = var.buckets.bronze
      BALDE_APOIO  = var.buckets.apoio
      SEGREDO      = aws_secretsmanager_secret.salesforce.arn
    }
  }
  depends_on = [aws_iam_role_policy.funcao]
}

resource "aws_lambda_function_event_invoke_config" "tentativas" {
  function_name          = aws_lambda_function.ingestao.function_name
  maximum_retry_attempts = var.tentativas
  destination_config {
    on_failure { destination = aws_sqs_queue.falhas.arn }
  }
}

# ---------------------------------------------------------------- agenda

data "aws_iam_policy_document" "confia_agenda" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.atual.account_id]
    }
  }
}

data "aws_iam_policy_document" "agenda" {
  statement {
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.ingestao.arn]
  }
}

resource "aws_iam_role" "agenda" {
  count              = var.agenda == null ? 0 : 1
  name               = "${local.nome}-agenda"
  assume_role_policy = data.aws_iam_policy_document.confia_agenda.json
}

resource "aws_iam_role_policy" "agenda" {
  count  = var.agenda == null ? 0 : 1
  name   = "chamar"
  role   = aws_iam_role.agenda[0].id
  policy = data.aws_iam_policy_document.agenda.json
}

resource "aws_scheduler_schedule" "diaria" {
  count                        = var.agenda == null ? 0 : 1
  name                         = local.nome
  schedule_expression          = var.agenda
  schedule_expression_timezone = "America/Sao_Paulo"
  flexible_time_window { mode = "OFF" }
  target {
    arn      = aws_lambda_function.ingestao.arn
    role_arn = aws_iam_role.agenda[0].arn
  }
}
