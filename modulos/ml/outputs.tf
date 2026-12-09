output "repositorio" {
  description = "URL do repositório ECR da imagem de score."
  value       = aws_ecr_repository.score.repository_url
}

output "funcoes" {
  description = "Nome das funções de score (vazio sem imagem)."
  value       = { for k, f in aws_lambda_function.score : k => f.function_name }
}

output "url_da_api" {
  description = "Endereço da API de score (null sem imagem)."
  value       = local.com_imagem ? aws_lambda_function_url.api[0].function_url : null
}
