"""Connexion à la base, partagée par tous les scripts.
Modifiable avec la variable d'environnement NEO_DB."""
import os
import psycopg

DSN = os.environ.get("NEO_DB", "postgresql://neo:neo@localhost:5432/neo_sousse")


def connexion():
    return psycopg.connect(DSN, options="-c search_path=neo -c timezone=Africa/Tunis")
