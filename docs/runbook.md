# Runbook

Os cenários de drift, política posta à mão e estado perdido foram provocados no emulador por [`scripts/falhas.py`](../scripts/falhas.py); os números estão em [`resultados/falhas.json`](../resultados/falhas.json).

## O plan de um PR mostra mudança que ninguém pediu (drift)

Alguém mudou um recurso fora do Terraform, pelo console ou pela CLI.

1. Leia o plano comentado no PR: cada recurso com `update` ou `create` sem mudança no código é drift.
2. Pergunte quem mudou e por quê. Se a mudança à mão estava certa (por exemplo, mais memória numa Lambda durante um incidente), **leve-a para o código** no mesmo PR; senão o próximo apply desfaz.
3. Se estava errada, o apply aprovado conserta. No emulador, 3 mudanças à mão (bloqueio público tirado, Lambda com 900 s e 3 GB, fila de falhas apagada) viraram 5 mudanças no plan, e o plan seguinte ao apply saiu limpo.

## Uma política foi posta à mão num papel

Com `aws_iam_role_policies_exclusive` e `aws_iam_role_policy_attachments_exclusive` em todos os papéis, o plan mostra a política estranha e o apply a remove. **Antes de aprovar o apply, descubra quem pôs e por quê:** se um serviço parou de funcionar sem ela, falta uma permissão de verdade no código, e ela entra no código com o menor escopo possível.

Sem o dono exclusivo, a política passava pelo plan e pelo `checar_iam.py`. Não tire esses recursos.

## O arquivo de estado sumiu

**Não rode apply.** Sem estado, o Terraform acha que nada existe e tenta criar tudo de novo. No emulador, o apply às cegas deu 13 erros de "já existe" e criou 3 recursos em dobro, que ficaram órfãos.

1. Pare o pipeline de apply (rejeite a aprovação pendente no ambiente `producao`).
2. Com o backend S3 (seção abaixo), recupere a versão anterior do objeto de estado: o bucket de estado tem versionamento.
3. Sem cópia, reconstrua com `terraform import` (ou blocos `import {}`) recurso por recurso, começando pelos que têm nome fixo: buckets, papéis IAM, bancos Glue, segredo, repositório ECR e grupos de registro.
4. Rode `terraform plan`: o estado está bom quando o plan não quer criar nada.
5. Apague à mão os recursos que um apply às cegas tenha duplicado (os que não têm nome único).

## Ligar o backend S3 (quando houver conta)

Copie `ambientes/backend.hcl.exemplo` para `ambientes/backend.hcl` e preencha. Em `ambientes/<amb>/providers.tf`, descomente `backend "s3" {}` e rode:

```bash
terraform init -backend-config=../backend.hcl -backend-config="key=<amb>/terraform.tfstate" -migrate-state
```

O bucket de estado precisa de versionamento e de bloqueio público; a trava é a nativa do S3 (`use_lockfile = true`).

## Aplicar na AWS de verdade

1. Configure a credencial OIDC do GitHub no `apply.yml` (`aws-actions/configure-aws-credentials`), no lugar do ciclo no emulador.
2. Aplique **dev** antes e confira o alarme de orçamento (US$ 5 em dev, US$ 10 em prod).
3. Aprove o apply de prod no ambiente `producao`.

## Desligar tudo

```bash
cd ambientes/dev && terraform destroy
```

Dev aceita destruir bucket com objetos; prod não, de propósito: esvazie os buckets antes, ou guarde os dados.

## Um apply está esperando aprovação há muito tempo

Ele espera a aprovação no ambiente `producao`, em *Actions*. Sem conta AWS, o apply só roda o ciclo no emulador: aprovar não cria nada de verdade. Rejeite se o commit não deveria ir para produção.

## Aprovar o apply

Cada push na `main` roda o plan e, se ele passar, deixa um apply esperando no ambiente `producao`. Só a execução mais nova fica na fila: um push novo cancela a anterior (`concurrency` em `apply.yml`).

1. Abra *Actions → apply* e clique na execução com o selo **Waiting**.
2. Leia o plan da mesma versão (*Actions → plan*): o que vai ser criado, mudado ou destruído.
3. Clique em **Review deployments**, marque `producao` e escolha **Approve and deploy**. Para não aplicar, escolha **Reject**.

Hoje o apply roda o ciclo no emulador (aplica, confere, destrói e reaplica), sem conta AWS.
