"""python scripts/exportar_contrato.py CAMINHO/aws-data-lake-revops

Escreve contrato/tabelas.json com as colunas das tabelas silver e gold do contrato do projeto 07,
para o Terraform não ter uma segunda cópia escrita à mão.
"""
import importlib.util
import json
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent


def carregar(repo: Path):
    spec = importlib.util.spec_from_file_location("contrato", repo / "lago" / "contrato.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def tabelas(m) -> dict:
    return {camada: {nome: [{"nome": c, "tipo": t} for c, t in colunas.items()]
                     for nome, colunas in sorted(getattr(m, camada.upper()).items())}
            for camada in ("silver", "gold")}


if __name__ == "__main__":
    repo = Path(sys.argv[1] if len(sys.argv) > 1 else RAIZ.parent / "aws-data-lake-revops")
    out = RAIZ / "contrato" / "tabelas.json"
    t = tabelas(carregar(repo))
    out.write_text(json.dumps(t, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(out, {c: len(v) for c, v in t.items()})
