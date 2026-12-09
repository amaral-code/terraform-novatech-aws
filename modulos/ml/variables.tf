variable "prefixo" {
  description = "Começo do nome de tudo, com o ambiente: novatech-dev, novatech-prod."
  type        = string
}

variable "bucket_apoio" {
  description = "Bucket de apoio do módulo data-lake: as predições ficam em predicoes/."
  type        = string
}

variable "topico_de_aviso" {
  description = "ARN do tópico SNS onde o monitor de drift avisa."
  type        = string
}

variable "imagem" {
  description = "URI da imagem do projeto 15 no ECR. null cria só o repositório: a imagem é publicada depois pelo CI do projeto 15."
  type        = string
  default     = null
}

variable "agenda_drift" {
  description = "Quando o monitor de drift roda, no fuso de São Paulo."
  type        = string
  default     = "cron(0 7 ? * MON *)"
}

variable "dias_de_registro" {
  description = "Retenção do registro das funções, em dias."
  type        = number
  default     = 30
}

variable "imagens_guardadas" {
  description = "Quantas imagens o ECR guarda; as mais antigas são apagadas."
  type        = number
  default     = 10
}
