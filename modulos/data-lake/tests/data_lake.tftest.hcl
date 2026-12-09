mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_region" {
    defaults = { region = "us-east-1" }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

variables {
  prefixo = "novatech-teste"
}

run "quatro_camadas_com_o_id_da_conta" {
  command = plan
  assert {
    condition     = sort(keys(aws_s3_bucket.camada)) == tolist(["apoio", "bronze", "gold", "silver"])
    error_message = "O lago tem 4 buckets: bronze, silver, gold e apoio."
  }
  assert {
    condition     = aws_s3_bucket.camada["bronze"].bucket == "novatech-teste-bronze-123456789012"
    error_message = "O nome leva o prefixo, a camada e o id da conta."
  }
}

run "tudo_privado_e_versionado" {
  command = plan
  assert {
    condition = alltrue([for b in aws_s3_bucket_public_access_block.camada :
    b.block_public_acls && b.block_public_policy && b.ignore_public_acls && b.restrict_public_buckets])
    error_message = "Todo bucket bloqueia acesso público nas 4 chaves."
  }
  assert {
    condition     = alltrue([for v in aws_s3_bucket_versioning.camada : v.versioning_configuration[0].status == "Enabled"])
    error_message = "Todo bucket tem versionamento."
  }
}

run "prod_nao_apaga_bucket_com_dado" {
  command = plan
  assert {
    condition     = alltrue([for b in aws_s3_bucket.camada : !b.force_destroy])
    error_message = "Sem forcar_destruicao, destroy falha em bucket com objeto."
  }
}
