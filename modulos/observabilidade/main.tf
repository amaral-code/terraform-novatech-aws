data "aws_caller_identity" "atual" {}

resource "aws_sns_topic" "avisos" {
  name              = "${var.prefixo}-avisos"
  kms_master_key_id = "alias/aws/sns"
}

resource "aws_sns_topic_subscription" "email" {
  for_each  = toset(var.emails)
  topic_arn = aws_sns_topic.avisos.arn
  protocol  = "email"
  endpoint  = each.value
}

# Só o EventBridge e o CloudWatch desta conta publicam no tópico.
data "aws_iam_policy_document" "avisos" {
  statement {
    sid     = "ServicosDaConta"
    actions = ["sns:Publish"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com", "cloudwatch.amazonaws.com"]
    }
    resources = [aws_sns_topic.avisos.arn]
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.atual.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "avisos" {
  arn    = aws_sns_topic.avisos.arn
  policy = data.aws_iam_policy_document.avisos.json
}

resource "aws_cloudwatch_metric_alarm" "erro_na_ingestao" {
  alarm_name          = "${var.prefixo}-ingestao-com-erro"
  alarm_description   = "A ingestão do Salesforce falhou ao menos uma vez no dia."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = var.funcao_de_ingestao }
  statistic           = "Sum"
  period              = 86400
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.avisos.arn]
}

# Pior que falhar é não rodar: sem nenhuma chamada em 2 dias, avisa.
resource "aws_cloudwatch_metric_alarm" "ingestao_em_silencio" {
  alarm_name          = "${var.prefixo}-ingestao-em-silencio"
  alarm_description   = "A ingestão do Salesforce não rodou em 2 dias."
  namespace           = "AWS/Lambda"
  metric_name         = "Invocations"
  dimensions          = { FunctionName = var.funcao_de_ingestao }
  statistic           = "Sum"
  period              = 86400
  evaluation_periods  = 2
  threshold           = 1
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.avisos.arn]
}

resource "aws_cloudwatch_event_rule" "job_falhou" {
  name        = "${var.prefixo}-glue-job-falhou"
  description = "Job silver ou gold terminou com falha, erro ou tempo esgotado."
  event_pattern = jsonencode({
    source      = ["aws.glue"]
    detail-type = ["Glue Job State Change"]
    detail      = { jobName = var.jobs_glue, state = ["FAILED", "ERROR", "TIMEOUT"] }
  })
}

resource "aws_cloudwatch_event_target" "job_falhou" {
  rule = aws_cloudwatch_event_rule.job_falhou.name
  arn  = aws_sns_topic.avisos.arn
}

resource "aws_budgets_budget" "mensal" {
  count        = var.com_orcamento ? 1 : 0
  name         = "${var.prefixo}-mensal"
  budget_type  = "COST"
  limit_amount = tostring(var.limite_mensal_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  # 80% do gasto real e 100% da previsão: o segundo avisa antes de estourar
  dynamic "notification" {
    for_each = length(var.emails) > 0 ? { ACTUAL = 80, FORECASTED = 100 } : {}
    content {
      notification_type          = notification.key
      threshold                  = notification.value
      threshold_type             = "PERCENTAGE"
      comparison_operator        = "GREATER_THAN"
      subscriber_email_addresses = var.emails
    }
  }
}
