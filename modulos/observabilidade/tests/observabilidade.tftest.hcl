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
  prefixo            = "novatech-teste"
  funcao_de_ingestao = "ingestao"
  jobs_glue          = ["silver", "gold"]
}

run "orcamento_avisa_no_real_e_na_previsao" {
  command = plan
  variables {
    emails = ["alerta@novatech.example"]
  }
  assert {
    condition     = length(aws_budgets_budget.mensal[0].notification) == 2
    error_message = "Dois avisos: 80% do gasto real e 100% da previsão."
  }
  assert {
    condition     = aws_budgets_budget.mensal[0].limit_amount == "10"
    error_message = "Limite padrão de US$ 10."
  }
}

run "emulador_sem_orcamento" {
  command = plan
  variables {
    com_orcamento = false
  }
  assert {
    condition     = length(aws_budgets_budget.mensal) == 0
    error_message = "com_orcamento = false não cria o orçamento."
  }
}

run "silencio_conta_como_problema" {
  command = plan
  assert {
    condition     = aws_cloudwatch_metric_alarm.ingestao_em_silencio.treat_missing_data == "breaching"
    error_message = "Sem dado de invocação, o alarme de silêncio dispara."
  }
}
