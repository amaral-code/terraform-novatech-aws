data "aws_caller_identity" "atual" {}
data "aws_partition" "atual" {}
data "aws_region" "atual" {}

locals {
  conta    = data.aws_caller_identity.atual.account_id
  p        = data.aws_partition.atual.partition
  regiao   = data.aws_region.atual.region
  base     = replace(var.prefixo, "-", "_") # nome de banco Glue não aceita hífen
  bancos   = toset(["bronze", "silver", "gold"])
  bucket   = { for k, v in var.buckets : k => "arn:${local.p}:s3:::${v}" }
  glue_arn = "arn:${local.p}:glue:${local.regiao}:${local.conta}"
  registro = "arn:${local.p}:logs:${local.regiao}:${local.conta}:log-group:/aws-glue/*"
  # uma entrada por tabela: "silver/lead" => {camada, nome, colunas}
  tabelas = merge([for camada, ts in var.tabelas : {
    for nome, colunas in ts : "${camada}/${nome}" => { camada = camada, nome = nome, colunas = colunas }
  }]...)
}

resource "aws_glue_catalog_database" "camada" {
  for_each    = local.bancos
  name        = "${local.base}_${each.key}"
  description = "Camada ${each.key} do lago da NovaTech."
}

resource "aws_glue_catalog_table" "tabela" {
  for_each      = local.tabelas
  database_name = aws_glue_catalog_database.camada[each.value.camada].name
  name          = each.value.nome
  table_type    = "EXTERNAL_TABLE"
  parameters    = { classification = "parquet" }

  storage_descriptor {
    location      = "s3://${var.buckets[each.value.camada]}/${each.value.nome}/"
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"
    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
    }
    dynamic "columns" {
      for_each = each.value.colunas
      content {
        name = columns.value.nome
        type = columns.value.tipo
      }
    }
  }
}

# ---------------------------------------------------------------- papéis

data "aws_iam_policy_document" "confia_glue" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["glue.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.conta]
    }
  }
}

# Jobs: leem bronze e silver e o código; escrevem só silver e gold.
data "aws_iam_policy_document" "jobs" {
  statement {
    sid       = "LerCamadasECodigo"
    actions   = ["s3:GetObject"]
    resources = ["${local.bucket.bronze}/*", "${local.bucket.silver}/*", "${local.bucket.apoio}/codigo/*"]
  }
  statement {
    sid       = "EscreverSilverEGold"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${local.bucket.silver}/*", "${local.bucket.gold}/*"]
  }
  statement {
    sid       = "Listar"
    actions   = ["s3:ListBucket"]
    resources = [local.bucket.bronze, local.bucket.silver, local.bucket.gold]
  }
  statement {
    sid       = "Registrar"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [local.registro]
  }
}

resource "aws_iam_role" "jobs" {
  name               = "${var.prefixo}-glue-jobs"
  assume_role_policy = data.aws_iam_policy_document.confia_glue.json
}

resource "aws_iam_role_policy" "jobs" {
  name   = "lago"
  role   = aws_iam_role.jobs.id
  policy = data.aws_iam_policy_document.jobs.json
}

# Crawler: lê só a bronze e só mexe no banco bronze.
data "aws_iam_policy_document" "crawler" {
  statement {
    sid       = "LerBronze"
    actions   = ["s3:GetObject"]
    resources = ["${local.bucket.bronze}/*"]
  }
  statement {
    sid       = "ListarBronze"
    actions   = ["s3:ListBucket"]
    resources = [local.bucket.bronze]
  }
  statement {
    sid = "CatalogarBronze"
    actions = ["glue:GetDatabase", "glue:GetTable", "glue:GetTables", "glue:CreateTable", "glue:UpdateTable",
    "glue:GetPartitions", "glue:BatchGetPartition", "glue:BatchCreatePartition", "glue:UpdatePartition"]
    resources = ["${local.glue_arn}:catalog", "${local.glue_arn}:database/${local.base}_bronze",
    "${local.glue_arn}:table/${local.base}_bronze/*"]
  }
  statement {
    sid       = "Registrar"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = [local.registro]
  }
}

resource "aws_iam_role" "crawler" {
  count              = var.com_crawler ? 1 : 0
  name               = "${var.prefixo}-glue-crawler"
  assume_role_policy = data.aws_iam_policy_document.confia_glue.json
}

resource "aws_iam_role_policy" "crawler" {
  count  = var.com_crawler ? 1 : 0
  name   = "bronze"
  role   = aws_iam_role.crawler[0].id
  policy = data.aws_iam_policy_document.crawler.json
}

resource "aws_glue_crawler" "bronze" {
  count         = var.com_crawler ? 1 : 0
  name          = "${var.prefixo}-bronze"
  role          = aws_iam_role.crawler[0].arn
  database_name = aws_glue_catalog_database.camada["bronze"].name
  s3_target { path = "s3://${var.buckets.bronze}/salesforce/opportunity/" }
  s3_target { path = "s3://${var.buckets.bronze}/salesforce/lead/" }
  recrawl_policy { recrawl_behavior = "CRAWL_NEW_FOLDERS_ONLY" }
  schema_change_policy {
    update_behavior = "LOG"
    delete_behavior = "LOG"
  }
}

# ---------------------------------------------------------------- jobs

resource "aws_glue_job" "etapa" {
  for_each          = toset(["silver", "gold"])
  name              = "${var.prefixo}-${each.key}"
  role_arn          = aws_iam_role.jobs.arn
  glue_version      = "5.0"
  worker_type       = "G.1X"
  number_of_workers = var.trabalhadores
  timeout           = var.minutos_maximos
  max_retries       = 0
  execution_class   = "STANDARD"
  execution_property { max_concurrent_runs = 1 }
  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${var.buckets.apoio}/codigo/job.py"
  }
  default_arguments = {
    "--ETAPA"               = each.key
    "--BRONZE"              = "s3://${var.buckets.bronze}"
    "--SILVER"              = "s3://${var.buckets.silver}"
    "--GOLD"                = "s3://${var.buckets.gold}"
    "--extra-py-files"      = "s3://${var.buckets.apoio}/codigo/lago.zip"
    "--enable-metrics"      = "true"
    "--job-bookmark-option" = "job-bookmark-disable"
  }
}

resource "aws_glue_trigger" "agenda" {
  count    = var.agenda == null ? 0 : 1
  name     = "${var.prefixo}-agenda-silver"
  type     = "SCHEDULED"
  schedule = var.agenda
  actions { job_name = aws_glue_job.etapa["silver"].name }
}

resource "aws_glue_trigger" "depois_da_silver" {
  name = "${var.prefixo}-gold-depois-da-silver"
  type = "CONDITIONAL"
  predicate {
    conditions {
      job_name = aws_glue_job.etapa["silver"].name
      state    = "SUCCEEDED"
    }
  }
  actions { job_name = aws_glue_job.etapa["gold"].name }
}

# ---------------------------------------------------------------- athena

resource "aws_athena_workgroup" "consultas" {
  count         = var.com_athena ? 1 : 0
  name          = "${var.prefixo}-consultas"
  force_destroy = true
  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true
    bytes_scanned_cutoff_per_query     = var.teto_athena_mb * 1024 * 1024
    result_configuration {
      output_location = "s3://${var.buckets.apoio}/athena/"
      encryption_configuration { encryption_option = "SSE_S3" }
    }
  }
}
