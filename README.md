# terraform-novatech-aws

**PT** · [EN](#english)

A infraestrutura AWS da NovaTech (ingestão do Salesforce, lago de dados e serviço de score) em Terraform: 5 módulos, ambientes dev e prod, testes e CI com plan no PR e apply com aprovação.

> **Onde isto rodou.** A conta AWS do projeto não está ativada (ativar pede cartão de crédito). Por isso **todos os números abaixo vêm do [moto](https://github.com/getmoto/moto)**, um emulador da AWS que roda local. O código é para a AWS de verdade: sem a variável `endpoint`, o provider fala com a AWS. **Nada daqui foi aplicado numa conta real.**

## Problema

A infra estava em 4 templates CloudFormation, um por projeto (05 ingestão, 07 lago, 15 MLOps):

- **1.094 linhas, 53 recursos**, implantados à mão, stack por stack, sem ambiente de teste;
- papel IAM, tópico de aviso e alarme repetidos em cada template;
- nenhum teste: o erro aparecia no deploy;
- para desligar tudo, era preciso apagar cada stack e conferir no console.

## Solução

| Módulo | O que cria |
| --- | --- |
| [`data-lake`](modulos/data-lake) | 4 buckets (bronze, silver, gold, apoio): privados, criptografados, só com TLS e com as versões antigas apagadas em 30 dias |
| [`catalogo`](modulos/catalogo) | 3 bancos Glue, 7 tabelas geradas do contrato do projeto 07, crawler, jobs silver e gold com teto de 15 min, gatilhos e workgroup do Athena com limite de 100 MB por consulta |
| [`ingestao`](modulos/ingestao) | Lambda diária do Salesforce, segredo vazio, fila de falhas com 2 tentativas, agenda no fuso de São Paulo |
| [`ml`](modulos/ml) | ECR com as 10 imagens mais novas; API de score com URL assinada e monitor de drift quando há imagem |
| [`observabilidade`](modulos/observabilidade) | tópico de avisos, alarmes de erro e de silêncio da ingestão, aviso de job Glue com falha, orçamento com aviso em 80% do gasto e 100% da previsão |

- **Ambientes:** [`ambientes/dev`](ambientes/dev) e [`ambientes/prod`](ambientes/prod) chamam o mesmo [`modulos/novatech`](modulos/novatech) e só mudam os valores. Dev não tem agenda (nada cobra sozinho) e aceita destruir bucket com objeto; prod tem agenda, registro de 30 dias e orçamento de US$ 10.
- **Menor privilégio:** uma função, um papel. Cada Lambda escreve só no prefixo dela e lê só o segredo dela. O [`checar_iam.py`](scripts/checar_iam.py) lê o estado aplicado e falha se alguma política der ação ou recurso `*`.
- **Contrato:** as colunas das tabelas saem do `lago/contrato.py` do projeto 07 ([`exportar_contrato.py`](scripts/exportar_contrato.py)). O ciclo confere, no Glue do emulador, que as 7 tabelas ficaram iguais ao contrato.
- **Um comando:** [`ciclo.py`](scripts/ciclo.py) sobe um emulador, aplica, confere que o segundo `plan` não muda nada, destrói, procura sobra serviço por serviço e aplica de novo.
- **CI:** [`plan.yml`](.github/workflows/pr.yml) roda `fmt`, `validate`, os testes e o `plan` dos 2 ambientes, e comenta o plano no PR. [`apply.yml`](.github/workflows/apply.yml) só roda depois de aprovação no ambiente `producao` do GitHub.

## Resultado

Medido no emulador moto 5.2.7 com Terraform 1.17.2 e provider AWS 6.x ([`resultados/ciclo.json`](resultados/ciclo.json)):

| | dev | prod |
| --- | --- | --- |
| recursos criados | 67 | 73 |
| serviços AWS | 11 | 12 |
| políticas conferidas (IAM, bucket, SNS) / com curinga | 11 / 0 | 13 / 0 |
| tabelas diferentes do contrato | 0 de 7 | 0 de 7 |
| segundo `plan` | sem mudança | sem mudança |
| destroy: sobras no emulador | 0 | 0 |
| reaplicar: recursos | 67 | 73 |

- **Testes:** 16 `terraform test` com provider simulado (sem conta nem emulador) e 5 `pytest`.
- **Tempo:** o ciclo de cada ambiente (aplicar, plan de novo, destruir e reaplicar) leva cerca de 4 minutos no emulador: 3,8 min em dev e 3,7 min em prod. O tempo na AWS real vai ser outro.

**Não testado no emulador:** o orçamento (o provider trava depois de criar) e o workgroup do Athena (o moto não lista as tags dele). Os dois ficam desligados quando há `endpoint`, e só passam pelos testes com provider simulado. Detalhes em [docs/decisoes.md](docs/decisoes.md).

## Falhas provocadas

[`scripts/falhas.py`](scripts/falhas.py) provoca 3 falhas no ambiente dev, no emulador ([`resultados/falhas.json`](resultados/falhas.json)):

| Falha | O que aconteceu |
| --- | --- |
| **Drift:** bloqueio público tirado de um bucket, Lambda com 900 s e 3 GB, fila de falhas apagada, tudo à mão | o `plan` acusou as 3 mudanças (5 recursos), o `apply` consertou em 78 s e o `plan` seguinte saiu limpo |
| **Política com `Action: *` posta à mão** num papel, uma inline e outra anexada | **antes:** nem o `plan` nem o `checar_iam.py` viram (0 de 2; [`falhas_sem_dono_exclusivo.json`](resultados/falhas_sem_dono_exclusivo.json)). **Depois da correção:** o `plan` mostra as duas, e o `apply` as remove |
| **Estado perdido** | o `plan` quer criar os 67 recursos de novo; o `apply` às cegas dá 13 erros de "já existe" e deixa 3 recursos em dobro, órfãos |

**A correção da falha 2.** O Terraform só compara o que ele mesmo declarou, e o `checar_iam.py` lê o estado do Terraform: uma política posta pelo console fica invisível para os dois. Os 6 papéis ganharam `aws_iam_role_policies_exclusive` e `aws_iam_role_policy_attachments_exclusive`, e o Terraform passou a ser o único dono das políticas de cada papel. Um teste de módulo segura isso.

## Limites

- **Nada foi aplicado numa conta AWS.** Os números vêm do emulador, e o tempo e o comportamento na AWS vão ser outros.
- **O orçamento e o workgroup do Athena** só passam pelos testes com provider simulado.
- **O estado é local.** O backend S3 com versionamento está descrito, mas não ligado; o estado perdido é o pior caso medido.
- **O Terraform não vê o que ele não criou.** Bucket e tópico têm uma política só, que o Terraform declara, então mudá-la à mão aparece no `plan`. Mas um papel ou usuário IAM **novo**, criado pelo console, não aparece em lugar nenhum daqui; isso pede uma auditoria da conta (AWS Config ou IAM Access Analyzer), fora deste projeto.
- **O apply com aprovação roda o ciclo no emulador,** não na AWS.

O que fazer em cada situação está no [runbook](docs/runbook.md).

## Como rodar

```bash
python -m venv .venv && .venv/Scripts/pip install -r requirements.txt   # Linux/macOS: .venv/bin/pip
python scripts/ciclo.py dev prod        # ciclo inteiro no emulador, grava resultados/ciclo.json
```

Para testar só os módulos:

```bash
cd modulos/catalogo && terraform init && terraform test
```

Numa conta AWS ativa: `cd ambientes/dev && terraform init && terraform apply`, sem `-var endpoint`. Para desligar tudo: `terraform destroy`.

---

<a id="english"></a>

## English

NovaTech's AWS infrastructure (Salesforce ingestion, data lake and scoring service) in Terraform: 5 modules, dev and prod environments, tests, and CI with plan on PRs and apply after approval.

> **Where this ran.** The project's AWS account isn't activated (activation requires a credit card). So **every number below comes from [moto](https://github.com/getmoto/moto)**, a local AWS emulator. The code targets real AWS: without the `endpoint` variable, the provider talks to AWS. **Nothing here was applied to a real account.**

### Problem

The infrastructure lived in 4 CloudFormation templates, one per project (05 ingestion, 07 lake, 15 MLOps):

- **1,094 lines, 53 resources**, deployed by hand stack by stack, with no test environment;
- the same IAM role, alert topic and alarm repeated in each template;
- no tests, so errors showed up at deploy time;
- turning everything off meant deleting each stack and checking the console.

### Solution

- **5 modules:** `data-lake` (4 private, encrypted, TLS-only buckets), `catalogo` (Glue databases, 7 tables generated from project 07's contract, jobs capped at 15 minutes, Athena), `ingestao` (daily Lambda with a DLQ), `ml` (ECR, score API and drift monitor) and `observabilidade` (alerts, alarms, budget).
- **Environments:** dev and prod call the same stack with different values.
- **Least privilege:** one role per function. A script checks the applied state and fails on any `*` action or resource.
- **One command:** `scripts/ciclo.py` applies, checks that a second plan is empty, destroys, looks for leftovers in the emulator and re-applies.
- **CI:** fmt, validate, tests and a plan for both environments, commented on the PR. Apply runs only after approval in the `producao` GitHub environment.

### Result

Measured on moto 5.2.7:

| | dev | prod |
| --- | --- | --- |
| resources | 67 | 73 |
| AWS services | 11 | 12 |
| policies checked (IAM, bucket, SNS) / with wildcards | 11 / 0 | 13 / 0 |
| tables differing from the contract | 0 of 7 | 0 of 7 |
| second plan | no changes | no changes |
| leftovers after destroy | 0 | 0 |
| resources after re-apply | 67 | 73 |

- **Tests:** 16 `terraform test` runs with a mocked provider and 5 pytest tests.
- **Not exercised in the emulator:** the budget and the Athena workgroup. Both are covered only by the mocked-provider tests.

### Provoked failures and limits

[`scripts/falhas.py`](scripts/falhas.py) provokes 3 failures in dev:

- **Drift is caught.** Three manual changes (public access block removed, Lambda resized, DLQ deleted) show up in `plan`, `apply` repairs them, and the next plan is clean.
- **A hand-added `Action: *` policy was invisible.** Neither the plan nor `checar_iam.py` saw an inline or an attached wildcard policy (0 of 2). After making Terraform the exclusive owner of each role's policies, both show up in the plan, and apply removes them.
- **Lost state is the worst case.** A blind apply hits 13 "already exists" errors and leaves 3 duplicated resources behind.

Limits:
- Nothing was applied to a real AWS account.
- The budget and Athena are covered only by mocked tests.
- State is local.
- Terraform cannot see what it did not create: a brand-new IAM role or user made in the console needs an account-level audit (AWS Config, IAM Access Analyzer).

See the [runbook](docs/runbook.md).
