variable "prefixo" {
  description = "Começo do nome de tudo, com o ambiente: novatech-dev, novatech-prod."
  type        = string
}

variable "buckets" {
  description = "Nome do bucket de cada camada, do módulo data-lake."
  type        = object({ bronze = string, silver = string, gold = string, apoio = string })
}

variable "pacote" {
  description = "Caminho do .zip da função. Em produção, o pacote da release do projeto 05."
  type        = string
}

variable "handler" {
  description = "Ponto de entrada da função dentro do pacote."
  type        = string
  default     = "ingestao.app.handler"
}

variable "agenda" {
  description = "Quando a ingestão roda, no fuso de São Paulo. null desliga."
  type        = string
  default     = "cron(0 3 * * ? *)"
}

variable "dias_de_registro" {
  description = "Retenção do registro da função, em dias."
  type        = number
  default     = 30
}

variable "tentativas" {
  description = "Novas tentativas de uma chamada que falhou, antes de ir para a fila de falhas."
  type        = number
  default     = 2
}
