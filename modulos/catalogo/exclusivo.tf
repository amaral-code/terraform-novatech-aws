# O Terraform passa a ser o único dono das políticas de cada papel: uma política inline ou anexada
# à mão (pelo console, num atalho "temporário") aparece no plan como mudança, e o apply a tira.
# Sem isto, ela passava pelo plan e pelo checar_iam (scripts/falhas.py, falha 2).

resource "aws_iam_role_policies_exclusive" "jobs" {
  role_name    = aws_iam_role.jobs.name
  policy_names = [aws_iam_role_policy.jobs.name]
}

resource "aws_iam_role_policy_attachments_exclusive" "jobs" {
  role_name   = aws_iam_role.jobs.name
  policy_arns = []
}

resource "aws_iam_role_policies_exclusive" "crawler" {
  count        = var.com_crawler ? 1 : 0
  role_name    = aws_iam_role.crawler[0].name
  policy_names = [aws_iam_role_policy.crawler[0].name]
}

resource "aws_iam_role_policy_attachments_exclusive" "crawler" {
  count       = var.com_crawler ? 1 : 0
  role_name   = aws_iam_role.crawler[0].name
  policy_arns = []
}
