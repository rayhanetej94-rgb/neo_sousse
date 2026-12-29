"""ETL des mesures : CSV bruts -> nettoyage -> table neo.mesure.
  Extraction     : fichiers de donnees/a_traiter/
  Transformation : dates, unités, valeurs, capteurs connus, doublons
  Chargement     : ON CONFLICT DO NOTHING, donc relancer un fichier ne crée pas de doublon
Les lignes refusées vont dans donnees/rejets/ avec leur motif ; chaque passage est tracé dans etl_journal.
Usage : python etl/etl.py"""
import shutil
import sys
from pathlib import Path

import pandas as pd

RACINE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RACINE))
from config import connexion

A_TRAITER, TRAITES, REJETS = (RACINE / "donnees" / d for d in ("a_traiter", "traites", "rejets"))
COLONNES = ["uuid_capteur", "grandeur", "horodatage", "valeur", "unite"]


def lire_date(texte):
    """ISO 8601, ou jj/mm/aaaa hh:mm en heure de Tunis. NaT si illisible."""
    try:
        if "/" in texte:
            return pd.to_datetime(texte, format="%d/%m/%Y %H:%M").tz_localize("Africa/Tunis").tz_convert("UTC")
        d = pd.Timestamp(texte)
        return (d if d.tzinfo else d.tz_localize("Africa/Tunis")).tz_convert("UTC")
    except (ValueError, TypeError):
        return pd.NaT


def transformer(brut, unites, maintenant):
    """unites : {(uuid, grandeur): unité attendue}. Renvoie (valides, rejets, nombre de doublons)."""
    df = brut.copy()
    df["date"] = pd.to_datetime(df["horodatage"].map(lire_date), utc=True)
    df["v"] = pd.to_numeric(df["valeur"], errors="coerce")
    df["unite_attendue"] = [unites.get(cle) for cle in zip(df["uuid_capteur"], df["grandeur"])]

    en_mg = (df["unite"] == "mg/m³") & (df["unite_attendue"] == "µg/m³")
    df.loc[en_mg, "v"] *= 1000
    df.loc[en_mg, "unite"] = "µg/m³"

    df["motif"] = None
    for condition, motif in [
        (df["unite_attendue"].isna(), "capteur inconnu ou grandeur incompatible"),
        (df["date"].isna(), "date illisible"),
        (df["date"] > maintenant + pd.Timedelta(minutes=5), "date dans le futur"),
        (df["v"].isna(), "valeur manquante ou non numérique"),
        (df["v"] < 0, "valeur négative"),
        (df["unite"] != df["unite_attendue"], "unité inattendue"),
    ]:
        df.loc[condition & df["motif"].isna(), "motif"] = motif

    rejets = df.loc[df["motif"].notna(), COLONNES + ["motif"]]
    valides = df[df["motif"].isna()]
    uniques = valides.drop_duplicates(["uuid_capteur", "grandeur", "date"])
    return uniques, rejets, len(valides) - len(uniques)


def traiter(cn, fichier):
    brut = pd.read_csv(fichier, dtype=str, encoding="utf-8")
    if list(brut.columns) != COLONNES:
        raise ValueError(f"{fichier.name} : colonnes attendues {COLONNES}")
    unites = {(str(u), g): x for u, g, x in cn.execute(
        "SELECT uuid_capteur, code_grandeur, unite FROM capteur JOIN grandeur USING (code_type)")}
    valides, rejets, doublons = transformer(brut, unites, pd.Timestamp.now(tz="UTC"))

    with cn.transaction():      # tout le fichier, ou rien
        cur = cn.cursor()
        cur.execute("CREATE TEMP TABLE tampon (u UUID, g TEXT, t TIMESTAMPTZ, v NUMERIC) ON COMMIT DROP")
        with cur.copy("COPY tampon FROM STDIN") as copie:
            for l in valides.itertuples():
                copie.write_row((l.uuid_capteur, l.grandeur, l.date.to_pydatetime(), round(l.v, 3)))
        cur.execute("""INSERT INTO mesure (uuid_capteur, code_grandeur, horodatage, valeur)
                       SELECT u, g, t, v FROM tampon ON CONFLICT DO NOTHING""")
        charges = cur.rowcount
        doublons += len(valides) - charges
        cur.execute("""INSERT INTO etl_journal (fichier, lignes_lues, lignes_chargees, lignes_rejetees, lignes_doublons)
                       VALUES (%s, %s, %s, %s, %s)""", (fichier.name, len(brut), charges, len(rejets), doublons))

    if len(rejets):
        REJETS.mkdir(parents=True, exist_ok=True)
        rejets.to_csv(REJETS / f"rejets_{fichier.name}", index=False, encoding="utf-8")
    TRAITES.mkdir(parents=True, exist_ok=True)
    shutil.move(fichier, TRAITES / fichier.name)
    print(f"{fichier.name} : {len(brut)} lues, {charges} chargées, {len(rejets)} rejetées, {doublons} doublons")
    for motif, n in rejets["motif"].value_counts().items():
        print(f"    rejet : {n} x {motif}")


def main():
    fichiers = sorted(A_TRAITER.glob("*.csv"))
    if not fichiers:
        print("Aucun fichier à traiter. Lancez d'abord : python etl/simuler_sources.py")
        return
    with connexion() as cn:
        cn.autocommit = True
        for f in fichiers:
            traiter(cn, f)


if __name__ == "__main__":
    main()
