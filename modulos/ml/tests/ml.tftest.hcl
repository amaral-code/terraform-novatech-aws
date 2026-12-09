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
  prefixo         = "novatech-teste"
  bucket_apoio    = "a"
  topico_de_aviso = "arn:aws:sns:us-east-1:123456789012:avisos"
}

run "sem_imagem_so_o_repositorio" {
  command = plan
  assert {
    condition     = length(aws_lambda_function.score) == 0 && length(aws_scheduler_schedule.drift) == 0
    error_message = "Sem imagem, nenhuma função: só o ECR."
  }
}

run "com_imagem_api_e_drift" {
  command = plan
  variables {
    imagem = "123456789012.dkr.ecr.us-east-1.amazonaws.com/novatech-teste-lead-score:1"
  }
  assert {
    condition     = sort(keys(aws_lambda_function.score)) == tolist(["api", "drift"])
    error_message = "Com imagem, a API e o monitor de drift."
  }
  assert {
    condition     = aws_lambda_function_url.api[0].authorization_type == "AWS_IAM"
    error_message = "A URL da API exige assinatura IAM."
  }
}
