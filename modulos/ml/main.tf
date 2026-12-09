data "aws_caller_identity" "atual" {}
data "aws_partition" "atual" {}

locals {
  com_imagem = var.imagem != null
  apoio      = "arn:${data.aws_partition.atual.partition}:s3:::${var.bucket_apoio}"
  funcoes    = local.com_imagem ? toset(["api", "drift"]) : toset([])
}

resource "aws_ecr_repository" "score" {
  name                 = "${var.prefixo}-lead-score"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
}

resource "aws_ecr_lifecycle_policy" "score" {
  repository = aws_ecr_repository.score.name
  policy = jsonencode({ rules = [{
    rulePriority = 1
    description  = "guarda as ${var.imagens_guardadas} mais novas"
    selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = var.imagens_guardadas }
    action       = { type = "expire" }
  }] })
}

# Nome padrão /aws/lambda/<função>: a Lambda escreve aqui sem configurar nada, e a retenção fica nossa.
resource "aws_cloudwatch_log_group" "funcao" {
  for_each          = local.funcoes
  name              = "/aws/lambda/${var.prefixo}-score-${each.key}"
  retention_in_days = var.dias_de_registro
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

# API: só grava a predição que fez.
data "aws_iam_policy_document" "api" {
  count = local.com_imagem ? 1 : 0
  statement {
    sid       = "GravarPredicao"
    actions   = ["s3:PutObject"]
    resources = ["${local.apoio}/predicoes/*"]
  }
  statement {
    sid       = "Registrar"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.funcao["api"].arn}:*"]
  }
}

# Drift: lê as predições e avisa no tópico.
data "aws_iam_policy_document" "drift" {
  count = local.com_imagem ? 1 : 0
  statement {
    sid       = "LerPredicoes"
    actions   = ["s3:GetObject"]
    resources = ["${local.apoio}/predicoes/*"]
  }
  statement {
    sid       = "ListarPredicoes"
    actions   = ["s3:ListBucket"]
    resources = [local.apoio]
    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["predicoes/*"]
    }
  }
  statement {
    sid       = "Avisar"
    actions   = ["sns:Publish"]
    resources = [var.topico_de_aviso]
  }
  statement {
    sid       = "Registrar"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.funcao["drift"].arn}:*"]
  }
}

resource "aws_iam_role" "funcao" {
  for_each           = local.funcoes
  name               = "${var.prefixo}-score-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.confia_lambda.json
}

resource "aws_iam_role_policy" "funcao" {
  for_each = local.funcoes
  name     = each.key
  role     = aws_iam_role.funcao[each.key].id
  policy   = each.key == "api" ? data.aws_iam_policy_document.api[0].json : data.aws_iam_policy_document.drift[0].json
}

resource "aws_lambda_function" "score" {
  for_each      = local.funcoes
  function_name = "${var.prefixo}-score-${each.key}"
  role          = aws_iam_role.funcao[each.key].arn
  package_type  = "Image"
  image_uri     = var.imagem
  architectures = ["x86_64"]
  memory_size   = 1024
  timeout       = each.key == "api" ? 10 : 300
  publish       = each.key == "api"
  image_config {
    command = [each.key == "api" ? "servico.api.handler" : "servico.drift.handler"]
  }
  environment {
    variables = { BALDE = var.bucket_apoio, PREFIXO = "predicoes/", TOPICO = var.topico_de_aviso }
  }
  depends_on = [aws_iam_role_policy.funcao]
}

# A URL aponta para o alias: trocar de versão é mudar o alias, sem mudar o endereço.
resource "aws_lambda_alias" "producao" {
  count            = local.com_imagem ? 1 : 0
  name             = "producao"
  function_name    = aws_lambda_function.score["api"].function_name
  function_version = aws_lambda_function.score["api"].version
}

resource "aws_lambda_function_url" "api" {
  count              = local.com_imagem ? 1 : 0
  function_name      = aws_lambda_function.score["api"].function_name
  qualifier          = aws_lambda_alias.producao[0].name
  authorization_type = "AWS_IAM"
}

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

resource "aws_iam_role" "agenda" {
  count              = local.com_imagem ? 1 : 0
  name               = "${var.prefixo}-score-drift-agenda"
  assume_role_policy = data.aws_iam_policy_document.confia_agenda.json
}

resource "aws_iam_role_policy" "agenda" {
  count = local.com_imagem ? 1 : 0
  name  = "chamar"
  role  = aws_iam_role.agenda[0].id
  policy = jsonencode({ Version = "2012-10-17", Statement = [{
    Effect = "Allow", Action = "lambda:InvokeFunction", Resource = aws_lambda_function.score["drift"].arn
  }] })
}

resource "aws_scheduler_schedule" "drift" {
  count                        = local.com_imagem ? 1 : 0
  name                         = "${var.prefixo}-score-drift"
  schedule_expression          = var.agenda_drift
  schedule_expression_timezone = "America/Sao_Paulo"
  flexible_time_window { mode = "OFF" }
  target {
    arn      = aws_lambda_function.score["drift"].arn
    role_arn = aws_iam_role.agenda[0].arn
  }
}
