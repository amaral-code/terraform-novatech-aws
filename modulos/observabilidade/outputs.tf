output "topico" {
  description = "ARN do tópico de avisos."
  value       = aws_sns_topic.avisos.arn
}

output "alarmes" {
  description = "Nome dos alarmes do CloudWatch."
  value       = [aws_cloudwatch_metric_alarm.erro_na_ingestao.alarm_name, aws_cloudwatch_metric_alarm.ingestao_em_silencio.alarm_name]
}
