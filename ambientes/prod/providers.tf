terraform {
  required_version = ">= 1.10"
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
  }
  # Com conta ativa, o estado vai para S3 com trava nativa (terraform init -backend-config=../backend.hcl):
  # backend "s3" {}
}

variable "endpoint" {
  description = "Endereço do emulador (http://127.0.0.1:4566). null usa a AWS de verdade."
  type        = string
  default     = null
}

locals {
  emulador = var.endpoint != null
  servicos = ["s3", "iam", "sts", "glue", "athena", "lambda", "sqs", "sns", "scheduler", "cloudwatch", "logs",
  "budgets", "secretsmanager", "ecr", "events"]
}

provider "aws" {
  region = "us-east-1"

  # no emulador qualquer credencial serve; na AWS vêm do ambiente (OIDC no CI)
  access_key                  = local.emulador ? "emulador" : null
  secret_key                  = local.emulador ? "emulador" : null
  skip_credentials_validation = local.emulador
  skip_metadata_api_check     = local.emulador
  skip_requesting_account_id  = false
  s3_use_path_style           = local.emulador

  dynamic "endpoints" {
    for_each = local.emulador ? [1] : []
    content {
      s3             = var.endpoint
      iam            = var.endpoint
      sts            = var.endpoint
      glue           = var.endpoint
      athena         = var.endpoint
      lambda         = var.endpoint
      sqs            = var.endpoint
      sns            = var.endpoint
      scheduler      = var.endpoint
      cloudwatch     = var.endpoint
      logs           = var.endpoint
      budgets        = var.endpoint
      secretsmanager = var.endpoint
      ecr            = var.endpoint
      events         = var.endpoint
    }
  }

  # o moto 5.2.7 ignora as tags mandadas na criação do bucket: sem isto, todo plan acusaria tag faltando
  dynamic "ignore_tags" {
    for_each = local.emulador ? [1] : []
    content {
      keys = ["projeto", "gerenciado_por", "repositorio"]
    }
  }

  default_tags {
    tags = { projeto = "novatech", gerenciado_por = "terraform", repositorio = "terraform-novatech-aws" }
  }
}
