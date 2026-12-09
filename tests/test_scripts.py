import json
from pathlib import Path

from checar_iam import problemas

RAIZ = Path(__file__).resolve().parent.parent


def estado(*politicas):
    """Monta uma saída de `terraform show -json` com uma política por recurso, num módulo filho."""
    return {"values": {"root_module": {"child_modules": [{"resources": [
        {"address": f"module.x.aws_iam_role_policy.p{i}", "mode": "managed", "type": "aws_iam_role_policy",
         "values": {"policy": json.dumps({"Version": "2012-10-17", "Statement": st})}}
        for i, st in enumerate(politicas)]}]}}}


def test_politica_restrita_passa():
    assert problemas(estado([{"Effect": "Allow", "Action": "s3:PutObject", "Resource": "arn:aws:s3:::b/bronze/*"}])) == []


def test_acao_curinga_e_recurso_curinga_sao_apontados():
    p = problemas(estado([{"Effect": "Allow", "Action": ["s3:*"], "Resource": "*"}]))
    assert p == ["module.x.aws_iam_role_policy.p0 [0]: ação ['s3:*']", "module.x.aws_iam_role_policy.p0 [0]: recurso *"]


def test_deny_com_curinga_nao_conta():
    assert problemas(estado([{"Effect": "Deny", "Action": "s3:*", "Resource": "*"}])) == []


def test_contrato_tem_as_7_tabelas_do_projeto_07():
    contrato = json.loads((RAIZ / "contrato" / "tabelas.json").read_text(encoding="utf-8"))
    assert {c: sorted(t) for c, t in contrato.items()} == {
        "silver": ["lead", "lead_versoes", "oportunidade", "oportunidade_versoes"],
        "gold": ["conversao_por_canal", "fechamento_mensal", "pipeline_diario"],
    }


def test_ciclo_registrado_passou_nos_2_ambientes():
    ciclo = json.loads((RAIZ / "resultados" / "ciclo.json").read_text(encoding="utf-8"))
    for amb in ("dev", "prod"):
        r = ciclo[amb]
        assert r["plan_de_novo"]["codigo"] == 0
        assert r["destroy"]["sobras"] == {}
        assert r["apply"]["recursos"] == r["reaplicar"]["recursos"]
        assert r["apply"]["problemas_iam"] == []
