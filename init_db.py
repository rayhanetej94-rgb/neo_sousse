"""Crée la base de A à Z : schéma, données simulées, vues, tests des contraintes.
Usage : python init_db.py      (attention : le schéma "neo" est recréé à zéro)"""
from pathlib import Path
import psycopg
from config import DSN

SCRIPTS = ["01_schema.sql", "02_donnees.sql", "03_vues.sql", "05_tests_contraintes.sql"]

with psycopg.connect(DSN, autocommit=True) as cn:
    cn.add_notice_handler(lambda n: print("   ", n.message_primary) if "|" in n.message_primary else None)
    for nom in SCRIPTS:
        print("->", nom)
        cn.execute((Path(__file__).parent / "sql" / nom).read_text(encoding="utf-8"))
    n = cn.execute("SELECT count(*) FROM neo.mesure").fetchone()[0]
print(f"Base prête : {n} mesures chargées.")
