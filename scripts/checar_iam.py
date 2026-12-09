"""python scripts/checar_iam.py estado.json

Lê a saída de `terraform show -json` e aponta toda política que dá permissão
com ação curinga (`*` ou `servico:*`) ou recurso `*`. Deny não conta: negar tudo é o que se quer.
"""
import json
import sys

CAMPOS = {
    "aws_iam_role_policy": "policy",
    "aws_iam_role": "assume_role_policy",
    "aws_s3_bucket_policy": "policy",
    "aws_sns_topic_policy": "policy",
}


def recursos(modulo: dict):
    yield from modulo.get("resources", [])
    for filho in modulo.get("child_modules", []):
        yield from recursos(filho)


def lista(x) -> list:
    return x if isinstance(x, list) else [x]


def politicas(estado: dict) -> dict[str, dict]:
    raiz = estado.get("values", {}).get("root_module", {})
    return {r["address"]: json.loads(r["values"][CAMPOS[r["type"]]])
            for r in recursos(raiz) if r.get("mode") == "managed" and r["type"] in CAMPOS}


def problemas(estado: dict) -> list[str]:
    achados = []
    for endereco, doc in politicas(estado).items():
        for i, st in enumerate(lista(doc.get("Statement", []))):
            if st.get("Effect") != "Allow":
                continue
            acoes = lista(st.get("Action", []))
            curingas = [a for a in acoes if a == "*" or a.endswith(":*")]
            if curingas:
                achados.append(f"{endereco} [{i}]: ação {curingas}")
            if "*" in lista(st.get("Resource", [])):
                achados.append(f"{endereco} [{i}]: recurso *")
    return achados


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as f:
        estado = json.load(f)
    p = problemas(estado)
    print(f"{len(politicas(estado))} políticas, {len(p)} problemas")
    print("\n".join(p))
    sys.exit(1 if p else 0)
