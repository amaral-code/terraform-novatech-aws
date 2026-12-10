"""python scripts/falhas.py

Falhas provocadas no ambiente dev, num emulador moto que nasce e morre aqui:

1. drift: alguém muda recursos à mão no console. O plan percebe? O apply conserta?
2. política com curinga posta à mão num papel que o Terraform criou: uma inline e uma anexada. O plan e o checar_iam percebem?
3. estado perdido: o arquivo de estado some. O que o plan e o apply fazem?

Grava resultados/falhas.json.
"""
import json
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from checar_iam import problemas
from ciclo import RAIZ, TF, ThreadedMotoServer, cliente, porta_livre, recursos, terraform

PASTA = RAIZ / "ambientes" / "dev"
PREFIXO = "novatech-dev"


def mudancas(endpoint: str) -> tuple[int, list[str], float]:
    """Código do plan (0 sem mudança, 2 com mudança) e os endereços que ele quer mudar."""
    codigo, segundos, saida = terraform(PASTA, "plan", "-detailed-exitcode", "-out=falha.tfplan", endpoint=endpoint)
    assert codigo in (0, 2), saida[-3000:]
    plano = json.loads(subprocess.run([TF, "show", "-json", "falha.tfplan"], cwd=PASTA, capture_output=True, text=True,
                                      encoding="utf-8", check=True).stdout)
    (PASTA / "falha.tfplan").unlink()
    alvo = [f"{r['address']} ({'/'.join(r['change']['actions'])})" for r in plano.get("resource_changes", [])
            if r["change"]["actions"] != ["no-op"] and r["change"]["actions"] != ["read"]]
    return codigo, alvo, segundos


def estado() -> dict:
    return json.loads(subprocess.run([TF, "show", "-json"], cwd=PASTA, capture_output=True, text=True,
                                     encoding="utf-8", check=True).stdout)


def aplicar(endpoint: str) -> float:
    codigo, segundos, saida = terraform(PASTA, "apply", "-auto-approve", endpoint=endpoint)
    assert codigo == 0, saida[-3000:]
    return segundos


def papeis_no_estado(e: dict) -> dict[str, set[str]]:
    """Papel -> nomes das políticas inline que o Terraform conhece."""
    def todos(m):
        yield from m.get("resources", [])
        for f in m.get("child_modules", []):
            yield from todos(f)
    rs = list(todos(e["values"]["root_module"]))
    papeis = {r["values"]["name"]: set() for r in rs if r["type"] == "aws_iam_role"}
    for r in rs:
        if r["type"] == "aws_iam_role_policy":
            papeis.setdefault(r["values"]["role"], set()).add(r["values"]["name"])
    return papeis


def auditoria_na_conta(endpoint: str, e: dict) -> list[str]:
    """O que o Terraform não vê: políticas inline e anexadas que existem na conta e não no estado."""
    iam = cliente("iam", endpoint)
    sobra = []
    for papel, conhecidas in papeis_no_estado(e).items():
        for nome in iam.list_role_policies(RoleName=papel)["PolicyNames"]:
            if nome not in conhecidas:
                sobra.append(f"{papel}: inline {nome}")
        for p in iam.list_attached_role_policies(RoleName=papel)["AttachedPolicies"]:
            sobra.append(f"{papel}: anexada {p['PolicyName']}")
    return sobra


def drift(endpoint: str) -> dict:
    s3, lam, sqs = cliente("s3", endpoint), cliente("lambda", endpoint), cliente("sqs", endpoint)
    bucket = next(b["Name"] for b in s3.list_buckets()["Buckets"] if b["Name"].startswith(PREFIXO) and "bronze" in b["Name"])
    funcao = next(f["FunctionName"] for f in lam.list_functions()["Functions"] if f["FunctionName"].startswith(PREFIXO))
    fila = next(u for u in sqs.list_queues()["QueueUrls"] if PREFIXO in u)
    s3.delete_public_access_block(Bucket=bucket)
    lam.update_function_configuration(FunctionName=funcao, Timeout=900, MemorySize=3008)
    sqs.delete_queue(QueueUrl=fila)
    feitas = [f"bloqueio público tirado de {bucket}", f"{funcao} com 900 s e 3008 MB", f"fila {fila.rsplit('/', 1)[-1]} apagada"]
    codigo, alvo, s_plan = mudancas(endpoint)
    s_apply = aplicar(endpoint)
    codigo_depois, _, _ = mudancas(endpoint)
    return {"mudancas_a_mao": feitas, "plan_codigo": codigo, "plan_quer_mudar": alvo, "plan_segundos": s_plan,
            "apply_conserta_segundos": s_apply, "plan_depois_do_apply": codigo_depois}


def politica_a_mao(endpoint: str) -> dict:
    iam = cliente("iam", endpoint)
    e = estado()
    papel = next(p for p in papeis_no_estado(e) if "ingestao" in p)
    iam.put_role_policy(RoleName=papel, PolicyName="atalho-temporario", PolicyDocument=json.dumps(
        {"Version": "2012-10-17", "Statement": [{"Effect": "Allow", "Action": "*", "Resource": "*"}]}))
    # o emulador não tem as políticas da AWS (AdministratorAccess): a de curinga é criada na conta e anexada
    admin = iam.create_policy(PolicyName="atalho-admin", PolicyDocument=json.dumps(
        {"Version": "2012-10-17", "Statement": [{"Effect": "Allow", "Action": "*", "Resource": "*"}]}))["Policy"]["Arn"]
    iam.attach_role_policy(RoleName=papel, PolicyArn=admin)
    codigo, alvo, _ = mudancas(endpoint)
    e = estado()
    r = {"papel": papel, "plan_codigo": codigo, "plan_quer_mudar": alvo, "checar_iam_acha": problemas(e),
         "auditoria_na_conta_acha": auditoria_na_conta(endpoint, e)}
    if codigo == 2:  # com o dono exclusivo das políticas, o apply tira o atalho
        aplicar(endpoint)
        r["depois_do_apply_na_conta"] = auditoria_na_conta(endpoint, estado())
        r["plan_depois_do_apply"] = mudancas(endpoint)[0]
    else:
        iam.delete_role_policy(RoleName=papel, PolicyName="atalho-temporario")
        iam.detach_role_policy(RoleName=papel, PolicyArn=admin)
    return r


def estado_perdido(endpoint: str) -> dict:
    guardado = PASTA / "terraform.tfstate.guardado"
    shutil.move(PASTA / "terraform.tfstate", guardado)
    try:
        _, alvo, _ = mudancas(endpoint)
        criar = sum(1 for a in alvo if a.endswith("(create)"))
        cod_apply, segundos, saida = terraform(PASTA, "apply", "-auto-approve", endpoint=endpoint)
        erros = [linha.strip() for linha in saida.splitlines() if linha.startswith("Error:")]
        criados_de_novo = recursos(PASTA)
    finally:
        # o que o apply às cegas criou fica para trás; o estado verdadeiro volta
        for f in PASTA.glob("terraform.tfstate*"):
            if f != guardado:
                f.unlink()
        shutil.move(guardado, PASTA / "terraform.tfstate")
    return {"plan_quer_criar": criar, "apply_codigo": cod_apply, "apply_segundos": segundos,
            "apply_erros": len(erros), "tipos_de_erro": sorted({e.split(":")[1].strip()[:60] for e in erros}),
            "recursos_criados_em_dobro": criados_de_novo}


def main() -> int:
    servidor = ThreadedMotoServer(ip_address="127.0.0.1", port=porta_livre(), verbose=False)
    servidor.start()
    endpoint = f"http://127.0.0.1:{servidor._port}"
    resultado = {}
    try:
        subprocess.run([TF, "init", "-no-color", "-input=false"], cwd=PASTA, capture_output=True, check=True)
        for f in PASTA.glob("terraform.tfstate*"):
            f.unlink()
        t = time.perf_counter()
        aplicar(endpoint)
        resultado["apply_inicial_segundos"] = round(time.perf_counter() - t, 1)
        resultado["drift"] = drift(endpoint)
        resultado["politica_a_mao"] = politica_a_mao(endpoint)
        resultado["estado_perdido"] = estado_perdido(endpoint)
    finally:
        servidor.stop()
        for f in PASTA.glob("terraform.tfstate*"):
            f.unlink()  # o emulador morreu: estado sem infraestrutura seria mentira
    saida = RAIZ / "resultados" / "falhas.json"
    saida.write_text(json.dumps(resultado, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(resultado, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
