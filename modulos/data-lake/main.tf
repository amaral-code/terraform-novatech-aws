# Um bucket por camada, mais um para código dos jobs e resultados do Athena.
# Todos privados, criptografados, só com TLS e com as versões antigas apagadas.

data "aws_caller_identity" "atual" {}
data "aws_partition" "atual" {}

locals {
  camadas = toset(["bronze", "silver", "gold", "apoio"])
  # o id da conta no nome: nome de bucket é global na AWS
  nomes = { for c in local.camadas : c => "${var.prefixo}-${c}-${data.aws_caller_identity.atual.account_id}" }
}

resource "aws_s3_bucket" "camada" {
  for_each      = local.camadas
  bucket        = local.nomes[each.key]
  force_destroy = var.forcar_destruicao
}

resource "aws_s3_bucket_versioning" "camada" {
  for_each = aws_s3_bucket.camada
  bucket   = each.value.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "camada" {
  for_each = aws_s3_bucket.camada
  bucket   = each.value.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "camada" {
  for_each                = aws_s3_bucket.camada
  bucket                  = each.value.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "camada" {
  for_each = aws_s3_bucket.camada
  bucket   = each.value.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "camada" {
  for_each = aws_s3_bucket.camada
  bucket   = each.value.id
  rule {
    id     = "versoes-antigas"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = var.dias_versoes_antigas
    }
  }
  depends_on = [aws_s3_bucket_versioning.camada]
}

# Nega qualquer acesso sem TLS. Deny com Principal "*" é o padrão da AWS para esta regra.
data "aws_iam_policy_document" "so_tls" {
  for_each = aws_s3_bucket.camada
  statement {
    sid     = "SoComTLS"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [each.value.arn, "${each.value.arn}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "so_tls" {
  for_each   = aws_s3_bucket.camada
  bucket     = each.value.id
  policy     = data.aws_iam_policy_document.so_tls[each.key].json
  depends_on = [aws_s3_bucket_public_access_block.camada]
}
