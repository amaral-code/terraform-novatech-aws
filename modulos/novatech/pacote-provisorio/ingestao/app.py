"""Pacote provisório: deixa a função existir antes da primeira release do projeto 05.

O pacote real (aws-salesforce-ingestion) substitui este pela variável pacote_ingestao.
"""
import json
import os


def handler(evento, contexto):
    print(json.dumps({"aviso": "pacote provisório; publique a release do projeto 05", "bronze": os.environ.get("BALDE_BRONZE")}))
    return {"gravados": 0}
