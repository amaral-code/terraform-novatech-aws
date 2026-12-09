output "bancos" {
  description = "Nome do banco Glue de cada camada."
  value       = { for k, b in aws_glue_catalog_database.camada : k => b.name }
}

output "tabelas" {
  description = "Tabelas catalogadas, como camada/nome."
  value       = sort(keys(aws_glue_catalog_table.tabela))
}

output "jobs" {
  description = "Nome dos jobs silver e gold."
  value       = { for k, j in aws_glue_job.etapa : k => j.name }
}

output "workgroup" {
  description = "Workgroup do Athena (null quando desligado)."
  value       = var.com_athena ? aws_athena_workgroup.consultas[0].name : null
}
