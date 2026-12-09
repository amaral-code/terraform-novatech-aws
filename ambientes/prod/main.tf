variable "emails" {
  description = "Quem recebe os avisos de prod (fica em prod.auto.tfvars, fora do git)."
  type        = list(string)
  default     = []
}

module "novatech" {
  source             = "../../modulos/novatech"
  ambiente           = "prod"
  emails             = var.emails
  limite_mensal_usd  = 10
  dias_de_registro   = 30
  trabalhadores_glue = 2
  com_agendas        = true
  emulador           = local.emulador
}

output "novatech" {
  value = module.novatech
}
