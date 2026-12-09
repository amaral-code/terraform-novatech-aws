variable "ambiente" {
  description = "dev ou prod."
  type        = string
  validation {
    condition     = contains(["dev", "prod"], var.ambiente)
    error_message = "O ambiente é dev ou prod."
  }
}

variable "emails" {
  description = "Quem recebe avisos e o alerta do orçamento."
  type        = list(string)
  default     = []
}

variable "limite_mensal_usd" {
  description = "Limite do orçamento mensal do ambiente, em dólares."
  type        = number
}

variable "dias_de_registro" {
  description = "Retenção dos registros das funções, em dias."
  type        = number
}

variable "trabalhadores_glue" {
  description = "Workers G.1X de cada job Glue."
  type        = number
}

variable "com_agendas" {
  description = "Liga as agendas diárias (ingestão e jobs). Em dev, roda-se à mão."
  type        = bool
}

variable "pacote_ingestao" {
  description = "Zip da release do projeto 05. null usa o pacote provisório."
  type        = string
  default     = null
}

variable "imagem_score" {
  description = "URI da imagem do projeto 15. null cria só o repositório ECR."
  type        = string
  default     = null
}

variable "emulador" {
  description = "true quando aplica no moto: desliga orçamento e Athena, que o emulador não suporta."
  type        = bool
  default     = false
}
