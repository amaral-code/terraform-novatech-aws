variable "prefixo" {
  description = "Começo do nome de tudo, com o ambiente: novatech-dev, novatech-prod."
  type        = string
}

variable "emails" {
  description = "Quem recebe os avisos. Vazio cria o tópico sem assinatura."
  type        = list(string)
  default     = []
}

variable "funcao_de_ingestao" {
  description = "Nome da Lambda de ingestão, para os alarmes de erro e de silêncio."
  type        = string
}

variable "jobs_glue" {
  description = "Nome dos jobs Glue que avisam quando falham."
  type        = list(string)
}

variable "com_orcamento" {
  description = "Orçamento mensal com aviso. Desligado no emulador moto, onde o provider trava depois de criar."
  type        = bool
  default     = true
}

variable "limite_mensal_usd" {
  description = "Limite do orçamento mensal, em dólares."
  type        = number
  default     = 10
}
