module "novatech" {
  source             = "../../modulos/novatech"
  ambiente           = "dev"
  limite_mensal_usd  = 5
  dias_de_registro   = 7
  trabalhadores_glue = 2
  com_agendas        = false # em dev roda-se à mão: nada cobra sozinho
  emulador           = local.emulador
}

output "novatech" {
  value = module.novatech
}
