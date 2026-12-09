variable "prefixo" {
  description = "Começo do nome de tudo, com o ambiente: novatech-dev, novatech-prod."
  type        = string
}

variable "buckets" {
  description = "Nome do bucket de cada camada, do módulo data-lake."
  type        = object({ bronze = string, silver = string, gold = string, apoio = string })
}

variable "tabelas" {
  description = "Colunas das tabelas silver e gold, do contrato do projeto 07 (contrato/tabelas.json)."
  type        = map(map(list(object({ nome = string, tipo = string }))))
}

variable "trabalhadores" {
  description = "Workers G.1X de cada job Glue."
  type        = number
  default     = 2
}

variable "minutos_maximos" {
  description = "Teto de cada execução de job: job preso não cobra até o limite padrão de 48 h."
  type        = number
  default     = 15
}

variable "agenda" {
  description = "Quando a silver roda (a gold roda depois dela). null desliga a agenda."
  type        = string
  default     = "cron(30 6 * * ? *)"
}

variable "com_crawler" {
  description = "Crawler que cataloga a bronze. Conta nova da AWS pode ter o Glue fechado."
  type        = bool
  default     = true
}

variable "com_athena" {
  description = "Workgroup do Athena. Desligado no emulador moto, que não lista as tags do workgroup."
  type        = bool
  default     = true
}

variable "teto_athena_mb" {
  description = "Máximo de MB lidos por consulta no Athena."
  type        = number
  default     = 100
}
