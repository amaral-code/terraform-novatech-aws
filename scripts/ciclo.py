"""python scripts/ciclo.py dev [prod]

Um comando para o ciclo inteiro de cada ambiente, num emulador moto que nasce e morre aqui:
aplica, conta os recursos, confere que o segundo plan não muda nada, destrói,
procura sobra direto no emulador e aplica de novo. Grava os tempos em resultados/ciclo.json.
"""
import json
import logging
import os
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

import boto3
from moto.server import ThreadedMotoServer

sys.path.insert(0, str(Path(__file__).resolve().parent))
from checar_iam import politicas, problemas

logging.getLogger("werkzeug").setLevel(logging.ERROR)  # o moto imprime cada requisição

RAIZ = Path(__file__).resolve().parent.parent
TF = os.environ.get("TERRAFORM") or shutil.which("terraform") or "terraform"


def porta_livre() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def terraform(pasta: Path, *args: str, endpoint: str) -> tuple[int, float, str]:
    inicio = time.perf_counter()
    r = subprocess.run([TF, *args, "-no-color", "-input=false", f"-var=endpoint={endpoint}"],
                       check=False, cwd=pasta, capture_output=True, text=True, encoding="utf-8")
    return r.returncode, round(time.perf_counter() - inicio, 1), r.stdout + r.stderr


def recursos(pasta: Path) -> int:
    r = subprocess.run([TF, "state", "list"], check=False, cwd=pasta, capture_output=True, text=True)
    return sum(1 for linha in r.stdout.splitlines() if linha and ".data." not in linha and not linha.startswith("data."))


def cliente(servico: str, endpoint: str):
    return boto3.client(servico, endpoint_url=endpoint, region_name="us-east-1",
                        aws_access_key_id="emulador", aws_secret_access_key="emulador")


def colunas_diferentes(endpoint: str, prefixo: str) -> list[str]:
    """Compara cada tabela que o Glue do emulador guardou com o contrato do projeto 07."""
    contrato = json.loads((RAIZ / "contrato" / "tabelas.json").read_text(encoding="utf-8"))
    glue, base, diferentes = cliente("glue", endpoint), prefixo.replace("-", "_"), []
    for camada, tabelas in contrato.items():
        for nome, colunas in tabelas.items():
            t = glue.get_table(DatabaseName=f"{base}_{camada}", Name=nome)["Table"]
            guardadas = [{"nome": c["Name"], "tipo": c["Type"]} for c in t["StorageDescriptor"]["Columns"]]
            if guardadas != colunas:
                diferentes.append(f"{camada}/{nome}")
    return diferentes


def sobras(endpoint: str, prefixo: str) -> dict:
    """Tudo que ainda existe no emulador com o prefixo do ambiente, serviço por serviço."""
    c = lambda s: cliente(s, endpoint)
    banco = prefixo.replace("-", "_")
    achados = {
        "s3": [b["Name"] for b in c("s3").list_buckets()["Buckets"]],
        "lambda": [f["FunctionName"] for f in c("lambda").list_functions()["Functions"]],
        "iam": [r["RoleName"] for r in c("iam").list_roles()["Roles"]],
        "glue": [d["Name"] for d in c("glue").get_databases()["DatabaseList"]] + [j for j in c("glue").list_jobs()["JobNames"]],
        "sqs": c("sqs").list_queues().get("QueueUrls", []),
        "sns": [t["TopicArn"] for t in c("sns").list_topics()["Topics"]],
        "secretsmanager": [s["Name"] for s in c("secretsmanager").list_secrets()["SecretList"]],
        "ecr": [r["repositoryName"] for r in c("ecr").describe_repositories()["repositories"]],
        "scheduler": [s["Name"] for s in c("scheduler").list_schedules()["Schedules"]],
        "cloudwatch": [a["AlarmName"] for a in c("cloudwatch").describe_alarms()["MetricAlarms"]],
        "events": [r["Name"] for r in c("events").list_rules()["Rules"]],
        "logs": [g["logGroupName"] for g in c("logs").describe_log_groups()["logGroups"]],
    }
    return {s: [x for x in xs if prefixo in x or banco in x] for s, xs in achados.items() if any(prefixo in x or banco in x for x in xs)}


def ciclo(ambiente: str, endpoint: str) -> dict:
    pasta = RAIZ / "ambientes" / ambiente
    prefixo = f"novatech-{ambiente}"
    subprocess.run([TF, "init", "-no-color", "-input=false"], cwd=pasta, capture_output=True, check=True)
    for f in pasta.glob("terraform.tfstate*"):
        f.unlink()  # o emulador nasceu vazio: estado antigo seria mentira

    etapas = {}
    for nome, args in [("apply", ["apply", "-auto-approve"]), ("plan_de_novo", ["plan", "-detailed-exitcode"])]:
        codigo, segundos, saida = terraform(pasta, *args, endpoint=endpoint)
        etapas[nome] = {"codigo": codigo, "segundos": segundos}
        if nome == "apply":
            assert codigo == 0, saida[-3000:]
            etapas[nome]["recursos"] = recursos(pasta)
            estado = json.loads(subprocess.run([TF, "show", "-json"], cwd=pasta, capture_output=True, text=True,
                                               encoding="utf-8", check=True).stdout)
            etapas[nome]["politicas"] = len(politicas(estado))
            etapas[nome]["problemas_iam"] = problemas(estado)
            etapas[nome]["tabelas_fora_do_contrato"] = colunas_diferentes(endpoint, prefixo)
    sobra_antes = sobras(endpoint, prefixo)

    codigo, segundos, saida = terraform(pasta, "destroy", "-auto-approve", endpoint=endpoint)
    assert codigo == 0, saida[-3000:]
    etapas["destroy"] = {"codigo": codigo, "segundos": segundos, "sobras": sobras(endpoint, prefixo)}

    codigo, segundos, saida = terraform(pasta, "apply", "-auto-approve", endpoint=endpoint)
    assert codigo == 0, saida[-3000:]
    etapas["reaplicar"] = {"codigo": codigo, "segundos": segundos, "recursos": recursos(pasta)}

    terraform(pasta, "destroy", "-auto-approve", endpoint=endpoint)  # sai limpo
    return {"servicos_com_recursos": len(sobra_antes), **etapas}


def main(ambientes: list[str]) -> int:
    servidor = ThreadedMotoServer(ip_address="127.0.0.1", port=porta_livre(), verbose=False)
    servidor.start()
    endpoint = f"http://127.0.0.1:{servidor._port}"
    try:
        resultado = {a: ciclo(a, endpoint) for a in ambientes}
    finally:
        servidor.stop()

    saida = RAIZ / "resultados" / "ciclo.json"
    saida.parent.mkdir(exist_ok=True)
    anterior = json.loads(saida.read_text(encoding="utf-8")) if saida.exists() else {}
    saida.write_text(json.dumps(anterior | resultado, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    falhou = False
    for a, r in resultado.items():
        ok = (r["plan_de_novo"]["codigo"] == 0 and not r["apply"]["problemas_iam"] and not r["apply"]["tabelas_fora_do_contrato"] and not r["destroy"]["sobras"]
              and r["apply"]["recursos"] == r["reaplicar"]["recursos"])
        falhou |= not ok
        print(f"{a}: {r['apply']['recursos']} recursos em {r['servicos_com_recursos']} serviços | apply {r['apply']['segundos']} s"
              f" | {r['apply']['politicas']} políticas, {len(r['apply']['problemas_iam'])} com curinga"
              f" | {len(r['apply']['tabelas_fora_do_contrato'])} tabelas fora do contrato"
              f" | plan de novo {'sem mudança' if r['plan_de_novo']['codigo'] == 0 else 'COM MUDANÇA'}"
              f" | destroy {r['destroy']['segundos']} s, sobras {r['destroy']['sobras'] or 0}"
              f" | reaplicar {r['reaplicar']['segundos']} s, {r['reaplicar']['recursos']} recursos | {'ok' if ok else 'FALHOU'}")
    return 1 if falhou else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or ["dev"]))
