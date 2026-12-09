output "buckets" {
  description = "Nome de cada bucket por camada (bronze, silver, gold, apoio)."
  value       = { for c, b in aws_s3_bucket.camada : c => b.bucket }
}

output "arns" {
  description = "ARN de cada bucket por camada."
  value       = { for c, b in aws_s3_bucket.camada : c => b.arn }
}
