"""Simule l'export CSV envoyé par les capteurs, avec les défauts d'une vraie source :
doublons, valeurs manquantes ou négatives, capteur inconnu, unité en mg/m³, dates au format français.
Usage : python etl/simuler_sources.py"""
import csv
import random
import sys
from datetime import datetime, timedelta
from pathlib import Path

RACINE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RACINE))
from config import connexion

PLAGES = {"PM25": (6, 30), "PM10": (15, 60), "NO2": (8, 40), "DEBIT": (80, 1200), "VITESSE": (12, 55),
          "CONSO": (30, 80), "REMPLISSAGE": (0, 100), "ECLAIREMENT": (0, 30)}


def main():
    with connexion() as cn:
        capteurs = cn.execute("""SELECT c.uuid_capteur, g.code_grandeur, g.unite FROM capteur c
                                 JOIN grandeur g USING (code_type) WHERE c.statut = 'ACTIF'
                                 ORDER BY 1, 2""").fetchall()
        maintenant = cn.execute("SELECT now()").fetchone()[0].replace(second=0, microsecond=0)
    lignes = []
    for minutes in (45, 30, 15):
        t = maintenant - timedelta(minutes=minutes)
        if t.minute == 0:
            t -= timedelta(minutes=5)                    # l'heure pile est déjà dans le jeu de données
        for uuid, grandeur, unite in capteurs:
            v = round(random.uniform(*PLAGES[grandeur]), 2)
            date = t.isoformat()
            tirage = random.random()
            if tirage < 0.03:
                v = ""                                   # valeur manquante
            elif tirage < 0.05:
                v = -v                                   # valeur impossible
            elif tirage < 0.10 and unite == "µg/m³":
                v, unite = round(v / 1000, 5), "mg/m³"   # autre unité
            elif tirage < 0.15:
                date = t.strftime("%d/%m/%Y %H:%M")      # date française, heure locale
            lignes.append([uuid, grandeur, date, v, unite])
    lignes += random.sample(lignes, 8)                   # doublons
    lignes.append(["00000000-0000-0000-0000-000000000000", "PM25", maintenant.isoformat(), 12, "µg/m³"])
    random.shuffle(lignes)

    dossier = RACINE / "donnees" / "a_traiter"
    dossier.mkdir(parents=True, exist_ok=True)
    fichier = dossier / f"mesures_{datetime.now():%Y%m%d_%H%M%S}.csv"
    with open(fichier, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["uuid_capteur", "grandeur", "horodatage", "valeur", "unite"])
        w.writerows(lignes)
    print(f"{len(lignes)} lignes écrites dans {fichier.relative_to(RACINE)}")


if __name__ == "__main__":
    main()
