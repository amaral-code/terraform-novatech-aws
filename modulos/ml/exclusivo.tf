# O Terraform passa a ser o único dono das políticas de cada papel: uma política inline ou anexada
# à mão (pelo console, num atalho "temporário") aparece no plan como mudança, e o apply a tira.
# Sem isto, ela passava pelo plan e pelo checar_iam (scripts/falhas.py, falha 2).

resource "aws_iam_role_policies_exclusive" "funcao" {
  for_each     = local.funcoes
  role_name    = aws_iam_role.funcao[each.key].name
  policy_names = [aws_iam_role_policy.funcao[each.key].name]
}

resource "aws_iam_role_policy_attachments_exclusive" "funcao" {
  for_each    = local.funcoes
  role_name   = aws_iam_role.funcao[each.key].name
  policy_arns = []
}

resource "aws_iam_role_policies_exclusive" "agenda" {
  count        = local.com_imagem ? 1 : 0
  role_name    = aws_iam_role.agenda[0].name
  policy_names = [aws_iam_role_policy.agenda[0].name]
}

resource "aws_iam_role_policy_attachments_exclusive" "agenda" {
  count       = local.com_imagem ? 1 : 0
  role_name   = aws_iam_role.agenda[0].name
  policy_arns = []
}
