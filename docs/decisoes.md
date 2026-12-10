# Decisões do projeto 23

Escritas antes do código. O que desviar fica registrado no fim.

## O que existe antes

A infraestrutura da NovaTech está em 4 templates CloudFormation, um por projeto:

| Projeto | Template | O que cria |
| --- | --- | --- |
| 05 ingestão Salesforce | `aws-salesforce-ingestion/infra/template.yaml` | balde, segredo, Lambda diária, fila de falhas, agenda, alarmes, orçamento de US$ 5 |
| 07 lago de dados | `aws-data-lake-revops/infra/template.yaml` | 3 bancos Glue, 7 tabelas, crawler, 2 jobs, gatilhos, workgroup do Athena, aviso de job com falha |
| 15 MLOps | `mlops-lead-scoring-aws/infra/registro.yaml` e `servico.yaml` | ECR, API de score, monitor de drift, agenda, alarmes |

Cada template se implanta sozinho, sem ambiente de teste, e repete papel IAM, tópico de aviso e alarme.

## D1. Onde roda

**A conta AWS não está ativada** (ativar exige cartão, e o dono decidiu não cadastrar). Então:

- O código é Terraform para a AWS de verdade: os mesmos arquivos aplicam numa conta ativa sem mudança, só sem a variável `endpoint`.
- **Os números deste projeto vêm do [moto](https://github.com/getmoto/moto)**, um emulador da AWS em Python que roda local, sem conta e sem Docker. O provider aponta para ele quando `endpoint` está preenchido.
- Teste de viabilidade feito antes desta decisão: S3, Glue (banco, tabela, job), Lambda, SQS, IAM e Scheduler criam, destroem e recriam no moto. **Dois recursos não:** o orçamento (o provider trava depois de criar) e o workgroup do Athena (o moto não acha o workgroup ao listar as tags). Os dois ficam atrás de variáveis, desligadas no emulador e ligadas na AWS; no emulador só passam por `validate` e `plan`.

Nada aqui foi aplicado numa conta AWS real, e o README diz isso.

## D2. Módulos

| Módulo | Recursos | Vem de |
| --- | --- | --- |
| `data-lake` | buckets bronze, silver e gold, e um de código e resultados; criptografia, bloqueio público, só TLS, versões antigas apagadas em 30 dias | 05 e 07 |
| `catalogo` | bancos e tabelas Glue a partir do contrato do lago, papel e jobs silver e gold, gatilhos, workgroup do Athena (opcional) | 07 |
| `ingestao` | segredo, Lambda, fila de falhas (DLQ), tentativas, agenda diária, registro | 05 |
| `ml` | repositório ECR, bucket de predições, monitor de drift e agenda; API de score só quando há imagem | 15 |
| `observabilidade` | tópico de aviso, alarmes de erro e de silêncio, aviso de job Glue com falha, orçamento (opcional) | 05, 07 e 15 |

**Um bucket por camada**, como o PDF pede, em vez das pastas num balde só dos projetos 05 e 07: cada camada ganha a própria política e o próprio ciclo de vida, e o papel de cada job aponta para o bucket que lê e o que escreve. Os jobs passam a receber o caminho de cada camada por argumento.

**As colunas das tabelas saem do contrato do projeto 07** (`lago/contrato.py`), exportado para `contrato/tabelas.json` por script. Elas não são escritas à mão em dois lugares.

## D3. Menor privilégio

- Uma função, um papel. Nenhuma ação `*` e nenhum recurso `*` em política nossa.
- Cada Lambda só escreve no prefixo que é dela e só lê o segredo que é dela.
- Papéis de serviço com `aws:SourceAccount` na confiança.
- Conferido por script sobre o `plan` em JSON, não por leitura.

## D4. Ambientes

`ambientes/dev` e `ambientes/prod` chamam os mesmos módulos com valores diferentes (prefixo dos nomes, retenção de registro, tamanho dos jobs, limite do orçamento, alarmes). Estado local; o backend S3 fica descrito para quando houver conta.

## D5. Um comando para destruir e recriar

`python scripts/ciclo.py dev` sobe o emulador, aplica, conta os recursos, destrói, confere que não sobrou nada e aplica de novo, medindo cada etapa.

## D6. CI/CD

- Em PR: `fmt`, `validate`, testes dos módulos (`terraform test`) e `plan` dos 2 ambientes contra o emulador, com o plano comentado no PR.
- Na main: `apply` que só roda depois de aprovação no ambiente `producao` do GitHub.

## Alternativas consideradas

Acrescentado na revisão de 10/12/2026. As escolhas não mudaram; o que faltava era o registro do que foi descartado e do custo de cada escolha.

| Decisão | Escolhida | Descartada | Por quê | Custo da escolha |
| --- | --- | --- | --- | --- |
| Ferramenta | Terraform | manter CloudFormation; AWS CDK | os 4 templates já mostravam a repetição; Terraform tem `plan` legível no PR, `terraform test` sem conta e roda contra o emulador | um provider de terceiros entre o código e a AWS: o provider 6 quebra com `AWS_ENDPOINT_URL` no ambiente, como medido no projeto 22 |
| Onde testar | emulador moto + `mock_provider` | LocalStack; conta AWS de teste | sem cartão não há conta; o moto roda sem Docker e sem conta | orçamento e workgroup do Athena não rodam no emulador (D1); o tempo medido não vale para a AWS |
| Ambientes | 2 pastas chamando o mesmo módulo | workspaces do Terraform; Terragrunt | as pastas deixam a diferença entre dev e prod visível num `diff`; workspaces escondem o ambiente numa variável de sessão | `providers.tf` repetido nas 2 pastas |
| Estado | local, com o backend S3 descrito | backend S3 + travamento desde já | sem conta, não há onde guardar o estado | estado perdido é o pior caso (falha provocada 3); com conta, o backend S3 versionado vem antes de tudo |
| Políticas IAM | inline por papel (`aws_iam_role_policy`) | políticas gerenciadas e anexadas | uma função, um papel, uma política: o dono é óbvio | o Terraform só vê as políticas que declarou: uma política posta à mão não aparece no `plan` sem o dono exclusivo (falha provocada 2) |

## Critérios de acerto

1. Os 2 ambientes aplicam, destroem sem sobra e reaplicam no emulador, com o mesmo número de recursos nas duas vezes.
2. Nenhuma política com ação ou recurso `*`.
3. Testes dos módulos passando sem emulador nem conta.
4. As colunas das 7 tabelas iguais às do contrato do projeto 07.

## Desvios

- **Tags de bucket no emulador.** O moto 5.2.7 ignora as tags mandadas junto com a criação do bucket, e todo `plan` acusava tag faltando. Quando há `endpoint`, o provider passa a desconsiderar as tags padrão (`ignore_tags`). A tag `camada` em cada bucket saiu, porque o nome já diz a camada. Na AWS, as tags são aplicadas normalmente.
- **`logging_config` das Lambdas saiu.** O moto não devolvia o campo, e ele era redundante: o grupo de registro já tem o nome padrão `/aws/lambda/<função>`, que é onde a Lambda escreve sem configuração.
- **`execution_class = "STANDARD"` declarado nos jobs Glue.** O emulador devolvia o valor padrão e o segundo `plan` mostrava mudança.
- **Testes dos módulos com provider simulado** (`mock_provider`), em vez de no emulador. Rodam em segundos e cobrem também o orçamento e o Athena, que o emulador não aceita.
- **O apply com aprovação roda o ciclo no emulador.** Sem conta, não há onde aplicar de verdade. O workflow diz o que trocar (credencial OIDC e tirar o `endpoint`) para valer na AWS.
- **Políticas conferidas: 11 em dev e 13 em prod.** São as de papel IAM, de bucket e do tópico. As de confiança (`assume_role_policy`) também entram, e nenhuma tem curinga. O `Deny s3:*` da regra de só-TLS é ignorado de propósito.

- **Falhas provocadas, depois da entrega (revisão de 10/12/2026).** O drift foi pego pelo plan. Uma política com curinga posta à mão, inline ou anexada, passava pelo plan e pelo `checar_iam.py`, porque os dois só veem o que o Terraform declarou. Os 6 papéis ganharam dono exclusivo das políticas, e os recursos passaram de 61 para 67 em dev e de 65 para 73 em prod. O estado perdido dá 13 erros e 3 recursos em dobro, e o runbook diz como recuperar.

## Resultado contra os critérios

1. Atendido: dev 61 e prod 65 recursos; destroy sem sobra; reaplicação com o mesmo número.
2. Atendido: 0 políticas com curinga.
3. Atendido: 15 testes dos módulos passando sem emulador nem conta.
4. Atendido: 7 de 7 tabelas iguais ao contrato, conferidas no Glue do emulador.
