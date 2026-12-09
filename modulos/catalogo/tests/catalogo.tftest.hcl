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
  tabelas = {
    silver = {
      lead = [{ nome = "id", tipo = "string" }, { nome = "canal", tipo = "string" }]
    }
    gold = {
      conversao_por_canal = [{ nome = "canal", tipo = "string" }, { nome = "taxa", tipo = "double" }]
    }
  }
}

run "uma_tabela_por_entrada_do_contrato" {
  command = plan
  assert {
    condition     = sort(keys(aws_glue_catalog_table.tabela)) == tolist(["gold/conversao_por_canal", "silver/lead"])
    error_message = "Cada tabela do contrato vira uma tabela Glue."
  }
  assert {
    condition     = tolist([for c in aws_glue_catalog_table.tabela["gold/conversao_por_canal"].storage_descriptor[0].columns : "${c.name}:${c.type}"]) == tolist(["canal:string", "taxa:double"])
    error_message = "As colunas saem do contrato, na mesma ordem e tipo."
  }
  assert {
    condition     = aws_glue_catalog_table.tabela["silver/lead"].storage_descriptor[0].location == "s3://s/lead/"
    error_message = "A tabela aponta para o bucket da própria camada."
  }
}

run "banco_sem_hifen" {
  command = plan
  assert {
    condition     = aws_glue_catalog_database.camada["gold"].name == "novatech_teste_gold"
    error_message = "Nome de banco Glue não aceita hífen."
  }
}

run "jobs_com_teto" {
  command = plan
  assert {
    condition     = alltrue([for j in aws_glue_job.etapa : j.timeout == 15 && j.max_retries == 0])
    error_message = "Job preso para em 15 min e não tenta de novo sozinho."
  }
}

run "emulador_sem_athena_e_dev_sem_agenda" {
  command = plan
  variables {
    com_athena = false
    agenda     = null
  }
  assert {
    condition     = length(aws_athena_workgroup.consultas) == 0 && length(aws_glue_trigger.agenda) == 0
    error_message = "Desligar Athena e agenda tira os recursos, não só os esvazia."
  }
}
