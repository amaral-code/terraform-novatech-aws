output "funcao" {
  description = "Nome da função de ingestão."
  value       = aws_lambda_function.ingestao.function_name
}

output "fila_de_falhas" {
  description = "URL da fila de falhas (DLQ)."
  value       = aws_sqs_queue.falhas.url
}

output "segredo" {
  description = "ARN do segredo do Salesforce (nasce vazio)."
  value       = aws_secretsmanager_secret.salesforce.arn
}
