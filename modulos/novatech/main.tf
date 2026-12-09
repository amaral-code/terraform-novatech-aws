# A NovaTech inteira: os 5 módulos ligados. Os ambientes só escolhem os valores.

locals {
  prefixo = "novatech-${var.ambiente}"
  tabelas = jsondecode(file("${path.module}/../../contrato/tabelas.json"))
}

data "archive_file" "provisorio" {
  type        = "zip"
  source_dir  = "${path.module}/pacote-provisorio"
  output_path = "${path.root}/build/ingestao-provisoria.zip"
}

module "data_lake" {
  source            = "../data-lake"
  prefixo           = local.prefixo
  forcar_destruicao = var.ambiente == "dev"
}

module "catalogo" {
  source        = "../catalogo"
  prefixo       = local.prefixo
  buckets       = module.data_lake.buckets
  tabelas       = local.tabelas
  trabalhadores = var.trabalhadores_glue
  agenda        = var.com_agendas ? "cron(30 6 * * ? *)" : null
  com_athena    = !var.emulador
}

module "ingestao" {
  source           = "../ingestao"
  prefixo          = local.prefixo
  buckets          = module.data_lake.buckets
  pacote           = coalesce(var.pacote_ingestao, data.archive_file.provisorio.output_path)
  agenda           = var.com_agendas ? "cron(0 3 * * ? *)" : null
  dias_de_registro = var.dias_de_registro
}

module "observabilidade" {
  source             = "../observabilidade"
  prefixo            = local.prefixo
  emails             = var.emails
  funcao_de_ingestao = module.ingestao.funcao
  jobs_glue          = values(module.catalogo.jobs)
  com_orcamento      = !var.emulador
  limite_mensal_usd  = var.limite_mensal_usd
}

module "ml" {
  source           = "../ml"
  prefixo          = local.prefixo
  bucket_apoio     = module.data_lake.buckets.apoio
  topico_de_aviso  = module.observabilidade.topico
  imagem           = var.imagem_score
  dias_de_registro = var.dias_de_registro
}
