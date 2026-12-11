# NovaTech infrastructure in Terraform · NovaTech

[![plan](https://github.com/amaral-code/terraform-novatech-aws/actions/workflows/pr.yml/badge.svg)](https://github.com/amaral-code/terraform-novatech-aws/actions/workflows/pr.yml) [![Release](https://img.shields.io/github/v/release/amaral-code/terraform-novatech-aws)](https://github.com/amaral-code/terraform-novatech-aws/releases)

[Português](README.md)

This is project 23 of the series.

## Explain it in 1 minute

1. **Problem:** infrastructure for 3 projects lived in 4 hand-deployed CloudFormation templates: 1,094 lines and 53 resources, with no tests.
2. **Decision:**
   - 5 Terraform modules;
   - dev and prod built from the same code;
   - one IAM role per function;
   - Terraform as the exclusive owner of each role's policies.
3. **Engineering:**
   - 16 mocked-provider `terraform test` runs;
   - a cycle: apply, check that a second plan is empty, destroy, hunt for leftovers, re-apply;
   - Glue tables generated from project 06's contract;
   - a plan on every PR, and apply only after approval.
4. **Proof:** in the moto emulator,
   - 67 resources in dev and 73 in prod;
   - 0 wildcard policies;
   - 0 tables differing from the contract;
   - 0 leftovers after destroy.
5. **What went wrong:**
   - A hand-added `Action: *` policy was invisible to both the plan and the checker.
   - With Terraform owning each role's policies exclusively, the plan shows it and apply removes it.
NovaTech's AWS infrastructure (Salesforce ingestion, data lake and scoring service) in Terraform: 5 modules, dev and prod environments, tests, and CI with plan on PRs and apply after approval.

> **Where this ran.** The project's AWS account isn't activated (activation requires a credit card). So **every number below comes from [moto](https://github.com/getmoto/moto)**, a local AWS emulator. The code targets real AWS: without the `endpoint` variable, the provider talks to AWS. **Nothing here was applied to a real account.**

## Problem

The infrastructure lived in 4 CloudFormation templates, one per project (05 ingestion, 06 lake, 19 MLOps):

- **1,094 lines, 53 resources**, deployed by hand stack by stack, with no test environment;
- the same IAM role, alert topic and alarm repeated in each template;
- no tests, so errors showed up at deploy time;
- turning everything off meant deleting each stack and checking the console.

## Solution

- **5 modules:** `data-lake` (4 private, encrypted, TLS-only buckets), `catalogo` (Glue databases, 7 tables generated from project 06's contract, jobs capped at 15 minutes, Athena), `ingestao` (daily Lambda with a DLQ), `ml` (ECR, score API and drift monitor) and `observabilidade` (alerts, alarms, budget).
- **Environments:** dev and prod call the same stack with different values.
- **Least privilege:** one role per function. A script checks the applied state and fails on any `*` action or resource.
- **One command:** `scripts/ciclo.py` applies, checks that a second plan is empty, destroys, looks for leftovers in the emulator and re-applies.
- **CI:** fmt, validate, tests and a plan for both environments, commented on the PR. Apply runs only after approval in the `producao` GitHub environment.

## Result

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

## Provoked failures and limits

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

## License

MIT
