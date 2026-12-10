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
  buckets = { bronze = "b", silver = "s", gold = "g", apoio = "a" }
  pacote  = "tests/pacote.zip"
}

run "falha_vai_para_a_fila_depois_de_2_tentativas" {
  command = plan
  assert {
    condition     = aws_lambda_function_event_invoke_config.tentativas.maximum_retry_attempts == 2
    error_message = "2 novas tentativas antes da fila de falhas."
  }
  assert {
    condition     = aws_sqs_queue.falhas.message_retention_seconds == 1209600
    error_message = "A falha fica 14 dias na fila."
  }
}

run "agenda_diaria_em_sao_paulo" {
  command = plan
  assert {
    condition     = aws_scheduler_schedule.diaria[0].schedule_expression_timezone == "America/Sao_Paulo"
    error_message = "A agenda segue o fuso da NovaTech."
  }
}

run "sem_agenda_nao_cria_papel_da_agenda" {
  command = plan
  variables {
    agenda = null
  }
  assert {
    condition     = length(aws_scheduler_schedule.diaria) == 0 && length(aws_iam_role.agenda) == 0
    error_message = "Sem agenda, nem a agenda nem o papel dela existem."
  }
}

run "terraform_e_o_unico_dono_das_politicas_do_papel" {
  command = plan
  assert {
    condition     = aws_iam_role_policies_exclusive.funcao.policy_names == toset(["ingestao"])
    error_message = "Só a política declarada fica no papel: uma posta à mão aparece no plan."
  }
  assert {
    condition     = length(aws_iam_role_policy_attachments_exclusive.funcao.policy_arns) == 0
    error_message = "Nenhuma política anexada ao papel da ingestão."
  }
}
