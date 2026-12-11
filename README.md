# Infraestrutura da NovaTech em Terraform · NovaTech

[![plan](https://github.com/amaral-code/terraform-novatech-aws/actions/workflows/pr.yml/badge.svg)](https://github.com/amaral-code/terraform-novatech-aws/actions/workflows/pr.yml) [![Release](https://img.shields.io/github/v/release/amaral-code/terraform-novatech-aws)](https://github.com/amaral-code/terraform-novatech-aws/releases)

[English](README.en.md)

A infraestrutura AWS da NovaTech (ingestão do Salesforce, lago de dados e serviço de score) em Terraform: 5 módulos, ambientes dev e prod, testes e CI com plan no PR e apply com aprovação. É o projeto 23 da série.

> **Onde isto rodou.** A conta AWS do projeto não está ativada (ativar pede cartão de crédito). Por isso **todos os números abaixo vêm do [moto](https://github.com/getmoto/moto)**, um emulador da AWS que roda local. O código é para a AWS de verdade: sem a variável `endpoint`, o provider fala com a AWS. **Nada daqui foi aplicado numa conta real.**

## Como explicar em 1 minuto

1. **Problema:** a infra de 3 projetos estava em 4 templates CloudFormation (1.094 linhas, 53 recursos), implantados à mão, sem teste e sem ambiente de teste.
2. **Decisão:** 5 módulos Terraform, ambientes dev e prod com o mesmo código, um papel por função, o Terraform como dono exclusivo das políticas de cada papel. Alternativas e custo em [docs/decisoes.md](docs/decisoes.md).
3. **Engenharia:** 16 `terraform test` com provider simulado; um ciclo que aplica, confere que o segundo plan não muda nada, destrói, procura sobra serviço por serviço e reaplica; tabelas do Glue geradas do contrato do projeto 06; plan comentado no PR e apply com aprovação.
4. **Prova:** 67 recursos em dev e 73 em prod; 0 políticas com curinga; 0 tabelas diferentes do contrato; 0 sobras depois do destroy. Tudo no emulador moto.
5. **O que deu errado:** uma política com `Action: *` posta à mão num papel não aparecia nem no plan nem no checador (0 de 2). Com o Terraform dono exclusivo das políticas, as duas aparecem e o apply as remove.

## Onde ele entra

```mermaid
flowchart LR
    CF["CloudFormation<br/>05, 06 e 19"] --> T["23 Terraform<br/>5 módulos"]
    C07["contrato do 06"] --> T
    T --> DEV["dev<br/>67 recursos"]
    T --> PROD["prod<br/>73 recursos"]
    PR["pull request"] -->|plan comentado| T
    T -->|aprovação| A["apply"]
```

## O que rodou e onde

| Peça | Ferramenta | Onde roda | Por quê |
| --- | --- | --- | --- |
| Módulos e ambientes | Terraform 1.17.2, provider AWS 6.x | emulador moto 5.2.7 | a conta AWS não foi ativada |
| Testes de módulo | `terraform test` com provider simulado | CI, sem conta | rápido e sem emulador |
| Ciclo e falhas | Python (`ciclo.py`, `falhas.py`) | local e no apply | aplica, confere, destrói e reaplica |
| Checagem de IAM | `checar_iam.py` sobre o estado | local e CI | barra ação ou recurso `*` |
| Plan no PR | GitHub Actions | GitHub | o revisor vê o que muda |
| Apply | GitHub Actions, ambiente `producao` | GitHub, com aprovação | ninguém aplica sozinho |

## Problema

A infra estava em 4 templates CloudFormation, um por projeto (05 ingestão, 06 lago, 19 MLOps):

- **1.094 linhas, 53 recursos**, implantados à mão, stack por stack, sem ambiente de teste;
- papel IAM, tópico de aviso e alarme repetidos em cada template;
- nenhum teste: o erro aparecia no deploy;
- para desligar tudo, era preciso apagar cada stack e conferir no console.

## Solução

| Módulo | O que cria |
| --- | --- |
| [`data-lake`](modulos/data-lake) | 4 buckets (bronze, silver, gold, apoio): privados, criptografados, só com TLS e com as versões antigas apagadas em 30 dias |
| [`catalogo`](modulos/catalogo) | 3 bancos Glue, 7 tabelas geradas do contrato do projeto 06, crawler, jobs silver e gold com teto de 15 min, gatilhos e workgroup do Athena com limite de 100 MB por consulta |
| [`ingestao`](modulos/ingestao) | Lambda diária do Salesforce, segredo vazio, fila de falhas com 2 tentativas, agenda no fuso de São Paulo |
| [`ml`](modulos/ml) | ECR com as 10 imagens mais novas; API de score com URL assinada e monitor de drift quando há imagem |
| [`observabilidade`](modulos/observabilidade) | tópico de avisos, alarmes de erro e de silêncio da ingestão, aviso de job Glue com falha, orçamento com aviso em 80% do gasto e 100% da previsão |

- **Ambientes:** [`ambientes/dev`](ambientes/dev) e [`ambientes/prod`](ambientes/prod) chamam o mesmo [`modulos/novatech`](modulos/novatech) e só mudam os valores. Dev não tem agenda (nada cobra sozinho) e aceita destruir bucket com objeto; prod tem agenda, registro de 30 dias e orçamento de US$ 10.
- **Menor privilégio:** uma função, um papel. Cada Lambda escreve só no prefixo dela e lê só o segredo dela. O [`checar_iam.py`](scripts/checar_iam.py) lê o estado aplicado e falha se alguma política der ação ou recurso `*`.
- **Contrato:** as colunas das tabelas saem do `lago/contrato.py` do projeto 06 ([`exportar_contrato.py`](scripts/exportar_contrato.py)). O ciclo confere, no Glue do emulador, que as 7 tabelas ficaram iguais ao contrato.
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

## Falhas e achados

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

## CI/CD

| Workflow | Quando | O que faz |
| --- | --- | --- |
| plan | push e pull request | fmt, validate, 16 testes de módulo, ruff, pytest e o plan dos 2 ambientes comentado no PR |
| apply | depois do plan na main, com aprovação no ambiente `producao` | o ciclo inteiro no emulador |
| release | tag `v*` | confere de novo e publica os módulos e os resultados |
| Dependabot | todo mês | actions, pip e providers do Terraform |

## Licença

MIT
