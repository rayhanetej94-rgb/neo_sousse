"""Rapport quotidien de la qualité de l'air (HTML), pour la veille par défaut.
Usage : python etl/rapport_quotidien.py [AAAA-MM-JJ]"""
import sys
from datetime import date, timedelta
from html import escape
from pathlib import Path

RACINE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RACINE))
from config import connexion

MOYENNES = """
SELECT v.arrondissement, g.libelle, g.unite, g.seuil_24h,
       round(avg(m.valeur), 1) AS moyenne, round(max(m.valeur), 1) AS maximum,
       avg(m.valeur) > g.seuil_24h AS depasse
FROM mesure m JOIN v_capteur v USING (uuid_capteur) JOIN grandeur g USING (code_grandeur)
WHERE g.code_grandeur IN ('PM25','PM10','NO2')
  AND m.horodatage >= %(jour)s::date AND m.horodatage < %(jour)s::date + 1
GROUP BY v.arrondissement, g.libelle, g.unite, g.seuil_24h
ORDER BY avg(m.valeur) / g.seuil_24h DESC"""

MUETS = """
SELECT v.arrondissement, v.lieu, v.statut FROM v_capteur v
WHERE v.code_type = 'AIR' AND NOT EXISTS (
  SELECT 1 FROM mesure m WHERE m.uuid_capteur = v.uuid_capteur
    AND m.horodatage >= %(jour)s::date AND m.horodatage < %(jour)s::date + 1)
ORDER BY 1, 2"""


def tableau(entetes, lignes):
    tete = "".join(f"<th>{escape(e)}</th>" for e in entetes)
    corps = "".join("<tr>" + "".join(f"<td>{escape(str(c))}</td>" for c in l) + "</tr>" for l in lignes)
    return f"<table><thead><tr>{tete}</tr></thead><tbody>{corps}</tbody></table>"


def main():
    jour = date.fromisoformat(sys.argv[1]) if len(sys.argv) > 1 else date.today() - timedelta(days=1)
    with connexion() as cn:
        mesures = cn.execute(MOYENNES, {"jour": jour}).fetchall()
        muets = cn.execute(MUETS, {"jour": jour}).fetchall()
    if not mesures:
        sys.exit(f"Aucune mesure de qualité de l'air pour le {jour:%d/%m/%Y}.")

    nb = sum(m[6] for m in mesures)
    zones = sorted({m[0] for m in mesures if m[6]})
    resume = (f"{nb} dépassement(s) de seuil sur 24 h, dans : {', '.join(zones)}." if nb
              else "Aucun dépassement de seuil sur 24 h.")
    lignes = [(a, l, f"{moy} {u}", f"{mx} {u}", f"{s:g} {u}", "⚠ Dépassé" if d else "Respecté")
              for a, l, u, s, moy, mx, d in mesures]
    html = f"""<!DOCTYPE html><html lang="fr"><head><meta charset="utf-8">
<title>Qualité de l'air du {jour:%d/%m/%Y}</title><style>
body{{font:16px/1.5 system-ui,sans-serif;max-width:900px;margin:40px auto;padding:0 20px;color:#1a1a19}}
table{{border-collapse:collapse;width:100%;margin:12px 0 32px;font-variant-numeric:tabular-nums}}
th,td{{text-align:left;padding:7px 10px;border-bottom:1px solid #dddcd6}}th{{font-size:14px;color:#55544f}}
</style></head><body><h1>Qualité de l'air du {jour:%d/%m/%Y}</h1><p><strong>{escape(resume)}</strong></p>
<h2>Moyennes par arrondissement</h2>
{tableau(["Arrondissement", "Polluant", "Moyenne", "Maximum horaire", "Seuil 24 h (OMS 2021)", "État"], lignes)}
<h2>Capteurs d'air sans mesure ce jour-là</h2>
{tableau(["Arrondissement", "Lieu", "Statut actuel"], muets) if muets else "<p>Aucun.</p>"}
<p>Données simulées, projet de module Neo-Sousse 2030.</p></body></html>"""
    dossier = RACINE / "rapports"
    dossier.mkdir(exist_ok=True)
    fichier = dossier / f"qualite_air_{jour}.html"
    fichier.write_text(html, encoding="utf-8")
    print(f"{resume}\nRapport : {fichier.relative_to(RACINE)}")


if __name__ == "__main__":
    main()
