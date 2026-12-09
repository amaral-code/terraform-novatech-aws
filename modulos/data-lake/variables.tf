variable "prefixo" {
  description = "Começo do nome de tudo, com o ambiente: novatech-dev, novatech-prod."
  type        = string
}

variable "dias_versoes_antigas" {
  description = "Dias até apagar a versão antiga de um objeto sobrescrito."
  type        = number
  default     = 30
}

variable "forcar_destruicao" {
  description = "Permite destruir bucket com objetos. Só em dev: em prod, apagar dado exige esvaziar à mão."
  type        = bool
  default     = false
}
