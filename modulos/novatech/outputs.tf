output "buckets" {
  value = module.data_lake.buckets
}

output "bancos" {
  value = module.catalogo.bancos
}

output "tabelas" {
  value = module.catalogo.tabelas
}

output "funcao_de_ingestao" {
  value = module.ingestao.funcao
}

output "fila_de_falhas" {
  value = module.ingestao.fila_de_falhas
}

output "repositorio_ecr" {
  value = module.ml.repositorio
}

output "topico_de_avisos" {
  value = module.observabilidade.topico
}
