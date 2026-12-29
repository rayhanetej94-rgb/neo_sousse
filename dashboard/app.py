"""Tableau de bord Neo-Sousse 2030.
Lancement, depuis la racine du projet : streamlit run dashboard/app.py"""
import sys
from pathlib import Path

import pandas as pd
import plotly.graph_objects as go
import streamlit as st

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from config import connexion

BLEU, ORANGE = "#257de0", "#f47230"
GRIS, ENCRE, GRILLE = "#666666", "#191919", "#e8e8e6"
ECHELLE = ["#cce3fd", "#84b9f3", "#338ced", "#1757ac", "#0e3d7e"]   # une teinte, du clair au foncé

st.set_page_config(page_title="Neo-Sousse 2030", page_icon="🏙️", layout="wide")


@st.cache_data(ttl=60, show_spinner="Lecture de la base…")
def sql(requete, params=None):
    with connexion() as cn:
        cur = cn.execute(requete, params)
        df = pd.DataFrame(cur.fetchall(), columns=[c.name for c in cur.description])
    for c in df.columns:      # NUMERIC arrive en Decimal : conversion en nombre
        if df[c].dtype == object:
            try:
                df[c] = pd.to_numeric(df[c])
            except (ValueError, TypeError):
                pass
    return df


def fr(x, decimales=0):
    return f"{x:,.{decimales}f}".replace(",", "\u202f").replace(".", ",")


def style(fig, hauteur=340, **k):
    fig.update_layout(height=hauteur, margin=dict(l=8, r=24, t=8, b=8), separators=", ",
                      plot_bgcolor="white", paper_bgcolor="white", bargap=0.35,
                      font=dict(color=ENCRE, size=13), hoverlabel=dict(bgcolor="white", font_color=ENCRE), **k)
    fig.update_xaxes(gridcolor=GRILLE, zeroline=False, tickfont_color=GRIS, automargin=True)
    fig.update_yaxes(gridcolor=GRILLE, zeroline=False, tickfont_color=GRIS, automargin=True)
    return fig


def barres(df, x, y, suffixe="", decimales=0, hauteur=340):
    """Barres horizontales triées, valeur écrite au bout."""
    d = df.sort_values(x)
    fig = go.Figure(go.Bar(x=d[x], y=d[y], orientation="h", marker=dict(color=BLEU, cornerradius=4),
                           text=[fr(v, decimales) + suffixe for v in d[x]], textposition="outside",
                           cliponaxis=False, hovertemplate="%{y} : %{text}<extra></extra>"))
    fig = style(fig, hauteur)
    fig.update_xaxes(showticklabels=False, showgrid=False, range=[0, float(d[x].max()) * 1.18])
    fig.update_yaxes(showgrid=False, tickfont_color=ENCRE)
    return fig


def afficher(fig):
    st.plotly_chart(fig, width="stretch", theme=None, config={"displayModeBar": False})


# ------------------------------ Filtres -------------------------------
st.title("Neo-Sousse 2030")
st.caption("Pilotage des données urbaines · données simulées · heure de Tunis")

arrondissements = sql("SELECT nom FROM arrondissement ORDER BY nom")["nom"].tolist()
f1, f2, f3, f4 = st.columns([4, 2, 2, 2], vertical_alignment="bottom")
choix = f1.multiselect("Arrondissements", arrondissements, placeholder="Tous")
jours = f2.selectbox("Période des courbes", [1, 3, 7, 14], index=2,
                     format_func=lambda j: "24 heures" if j == 1 else f"{j} jours")
fond = "carto-positron" if f3.toggle("Fond de carte", value=True, help="À désactiver sans connexion Internet") else "white-bg"
if f4.button("Actualiser", icon=":material/refresh:", width="stretch"):
    st.cache_data.clear()
    st.rerun()
zones = choix or arrondissements
P = {"zones": zones, "jours": jours}

# ------------------------------ KPI -----------------------------------
pollution = sql("SELECT * FROM v_pollution_24h WHERE arrondissement = ANY(%(zones)s) ORDER BY indice_pollution DESC", P)
dispo = sql("SELECT * FROM v_disponibilite WHERE arrondissement = ANY(%(zones)s)", P)
pred = sql("""SELECT count(*) AS n, coalesce(sum(cout_evite - cout), 0) AS eco
              FROM intervention i JOIN v_capteur v USING (uuid_capteur)
              WHERE nature = 'PREDICTIVE' AND debut >= date_trunc('month', now())
                AND v.arrondissement = ANY(%(zones)s)""", P).iloc[0]
co2 = sql("""SELECT coalesce(sum(t.economie_co2_kg), 0) AS kg FROM trajet t
             JOIN lieu l ON l.id_lieu = t.id_lieu_origine JOIN arrondissement a USING (id_arrondissement)
             WHERE t.depart > now() - interval '30 days' AND a.nom = ANY(%(zones)s)""", P).iloc[0, 0]

k = st.columns(4)
if len(pollution):
    pire = pollution.iloc[0]
    k[0].metric("Zone la plus polluée (24 h)", pire["arrondissement"])
    k[0].caption(f"Indice {fr(pire['indice_pollution'], 2)} : "
                 + ("⚠️ au-dessus du seuil" if pire["indice_pollution"] > 1 else "✅ sous le seuil"))
k[1].metric("Capteurs disponibles", f"{fr(100 * dispo['actifs'].sum() / dispo['nb_capteurs'].sum(), 1)} %")
k[1].caption(f"{dispo['actifs'].sum()} actifs sur {dispo['nb_capteurs'].sum()}")
k[2].metric("Économie du prédictif (ce mois)", f"{fr(pred['eco'])} TND")
k[2].caption(f"{int(pred['n'])} interventions prédictives")
k[3].metric("CO₂ évité (30 jours)", f"{fr(co2)} kg")
k[3].caption("Véhicules autonomes, trajets au départ des zones choisies")

air, capteurs, citoyens, mobilite = st.tabs(["Qualité de l'air", "Capteurs et maintenance", "Citoyens", "Mobilité"])

# ------------------------------ Air -----------------------------------
with air:
    g, d = st.columns(2)
    with g:
        st.subheader("Carte thermique de la pollution")
        pts = sql("""SELECT p.arrondissement, p.indice_pollution, p.pm25, p.pm10, p.no2,
                            avg(l.latitude) AS lat, avg(l.longitude) AS lon
                     FROM v_pollution_24h p JOIN arrondissement a ON a.nom = p.arrondissement
                     JOIN lieu l USING (id_arrondissement) WHERE p.arrondissement = ANY(%(zones)s)
                     GROUP BY 1, 2, 3, 4, 5""", P)
        fig = go.Figure(go.Densitymap(lat=pts["lat"], lon=pts["lon"], z=pts["indice_pollution"], radius=70,
                                      zmin=0, zmax=1.3, colorscale=[[0, "rgba(204,227,253,0)"], [0.3, "#84b9f3"],
                                                                   [0.65, "#257de0"], [1, "#0e3d7e"]],
                                      colorbar=dict(title="Indice", thickness=12), hoverinfo="skip"))
        fig.add_trace(go.Scattermap(lat=pts["lat"], lon=pts["lon"], mode="markers+text", text=pts["arrondissement"],
                                    textposition="top center", marker=dict(size=9, color=ENCRE),
                                    customdata=pts[["indice_pollution", "pm25", "pm10", "no2"]],
                                    hovertemplate="<b>%{text}</b><br>Indice %{customdata[0]}<br>PM2.5 %{customdata[1]} µg/m³"
                                                  "<br>PM10 %{customdata[2]} µg/m³<br>NO₂ %{customdata[3]} µg/m³<extra></extra>"))
        fig.update_layout(map=dict(style=fond, zoom=11.1, center=dict(lat=35.829, lon=10.615)),
                          height=420, margin=dict(l=0, r=0, t=0, b=0), showlegend=False)
        afficher(fig)
    with d:
        st.subheader("Indice de pollution sur 24 h")
        fig = barres(pollution, "indice_pollution", "arrondissement", decimales=2, hauteur=390)
        fig.update_traces(textposition="inside", insidetextanchor="end", textfont_color="white")
        fig.add_vline(x=1, line=dict(color=GRIS, width=1, dash="dash"))
        fig.update_xaxes(range=[0, max(1.25, float(pollution["indice_pollution"].max()) * 1.18)])
        afficher(fig)
        st.caption("Moyenne des rapports concentration / seuil OMS 24 h (PM2.5, PM10, NO₂). Ligne pointillée : seuil = 1.")

    st.subheader("À quelle heure l'air est-il le plus chargé ?")
    polluant = st.radio("Polluant", ["PM25", "PM10", "NO2"], horizontal=True, label_visibility="collapsed",
                        format_func={"PM25": "PM2.5", "PM10": "PM10", "NO2": "NO₂"}.get)
    h = sql("""SELECT v.arrondissement, extract(hour FROM m.horodatage)::int AS heure, round(avg(m.valeur), 1) AS valeur
               FROM mesure m JOIN v_capteur v USING (uuid_capteur)
               WHERE m.code_grandeur = %(pol)s AND m.horodatage > now() - %(jours)s * interval '1 day'
                 AND v.arrondissement = ANY(%(zones)s) GROUP BY 1, 2""", {**P, "pol": polluant})
    if len(h):
        t = h.pivot(index="arrondissement", columns="heure", values="valeur")
        t = t.loc[t.mean(axis=1).sort_values().index]
        fig = go.Figure(go.Heatmap(z=t.values, x=[f"{c} h" for c in t.columns], y=t.index, colorscale=ECHELLE,
                                   xgap=2, ygap=2, colorbar=dict(title="µg/m³", thickness=12),
                                   hovertemplate="%{y}, %{x} : %{z} µg/m³<extra></extra>"))
        fig = style(fig, 120 + 34 * len(t))
        fig.update_yaxes(tickfont_color=ENCRE)
        afficher(fig)
    with st.expander("Voir les données en tableau"):
        st.dataframe(pollution, hide_index=True, width="stretch")

# ------------------------------ Capteurs ------------------------------
with capteurs:
    g, d = st.columns(2)
    with g:
        st.subheader("Taux de disponibilité par arrondissement")
        afficher(barres(dispo, "taux_disponibilite", "arrondissement", " %", 1))
    with d:
        st.subheader("Interventions par mois et par nature")
        i = sql("""SELECT date_trunc('month', debut)::date AS mois, nature::text AS nature, count(*) AS n
                   FROM intervention JOIN v_capteur v USING (uuid_capteur)
                   WHERE v.arrondissement = ANY(%(zones)s) GROUP BY 1, 2 ORDER BY 1""", P)
        fig = go.Figure()
        for nature, nom, couleur in [("PREDICTIVE", "Prédictive", BLEU), ("CORRECTIVE", "Corrective", ORANGE),
                                     ("CURATIVE", "Curative", "#00b894")]:
            x = i[i["nature"] == nature]
            fig.add_bar(x=[f"{m:%m/%Y}" for m in x["mois"]], y=x["n"], name=nom, text=x["n"], textposition="outside",
                        cliponaxis=False, marker=dict(color=couleur, cornerradius=4),
                        hovertemplate=f"{nom}, %{{x}} : %{{y}}<extra></extra>")
        fig = style(fig, legend=dict(orientation="h", y=1.15, x=0))
        fig.update_layout(bargap=0.25, bargroupgap=0.08)
        fig.update_xaxes(type="category", categoryorder="array", showgrid=False,
                         categoryarray=[f"{m:%m/%Y}" for m in sorted(i["mois"].unique())])
        afficher(fig)
        st.caption("Le premier et le dernier mois sont incomplets.")
    st.subheader("Capteurs à remettre en service")
    ko = sql("""SELECT arrondissement AS "Arrondissement", lieu AS "Lieu", type_capteur AS "Type",
                       CASE statut WHEN 'EN_MAINTENANCE' THEN '🔧 En maintenance' ELSE '⛔ Hors service' END AS "Statut",
                       proprietaire AS "Propriétaire"
                FROM v_capteur WHERE statut <> 'ACTIF' AND arrondissement = ANY(%(zones)s) ORDER BY statut DESC, 1""", P)
    st.dataframe(ko, hide_index=True, width="stretch")

# ------------------------------ Citoyens ------------------------------
with citoyens:
    c = sql("""SELECT prenom || ' ' || left(nom, 1) || '.' AS citoyen, arrondissement, score_ecologique,
                      nb_participations, mode_prefere FROM v_engagement_citoyen
               WHERE arrondissement = ANY(%(zones)s) ORDER BY score_ecologique DESC""", P)
    g, d = st.columns([3, 2])
    with g:
        st.subheader("Citoyens les plus engagés")
        st.dataframe(c.head(10), hide_index=True, width="stretch", column_config={
            "citoyen": "Citoyen", "arrondissement": "Arrondissement", "mode_prefere": "Mode préféré",
            "score_ecologique": st.column_config.ProgressColumn("Score écologique", min_value=0, max_value=100, format="%.1f"),
            "nb_participations": "Consultations"})
        st.caption("Noms réduits à l'initiale : le tableau de bord n'expose pas l'identité complète.")
    with d:
        st.subheader("Mode de transport préféré")
        m = c.groupby("mode_prefere").size().reset_index(name="n")
        afficher(barres(m, "n", "mode_prefere", hauteur=380))

# ------------------------------ Mobilité ------------------------------
with mobilite:
    g, d = st.columns(2)
    with g:
        st.subheader("CO₂ évité par jour")
        j = sql("""SELECT date_trunc('day', depart)::date AS jour, sum(economie_co2_kg) AS kg
                   FROM trajet t JOIN lieu l ON l.id_lieu = t.id_lieu_origine JOIN arrondissement a USING (id_arrondissement)
                   WHERE a.nom = ANY(%(zones)s) AND depart < date_trunc('day', now()) GROUP BY 1 ORDER BY 1""", P)
        fig = go.Figure(go.Scatter(x=j["jour"], y=j["kg"], mode="lines", line=dict(color=BLEU, width=2),
                                   hovertemplate="%{x|%d/%m} : %{y:.1f} kg<extra></extra>"))
        fig = style(fig, hovermode="x")
        fig.update_xaxes(tickformat="%d/%m", showgrid=False)
        fig.update_yaxes(rangemode="tozero", ticksuffix=" kg")
        afficher(fig)
    with d:
        st.subheader("Position des véhicules")
        v = sql("SELECT * FROM v_derniere_position")
        fig = go.Figure(go.Scattermap(lat=v["latitude"], lon=v["longitude"], mode="markers", marker=dict(size=13, color=ORANGE),
                                      text=v["immatriculation"], customdata=v[["type_vehicule", "energie", "vitesse_kmh"]],
                                      hovertemplate="<b>%{text}</b><br>%{customdata[0]}, %{customdata[1]}<br>%{customdata[2]} km/h<extra></extra>"))
        fig.update_layout(map=dict(style=fond, zoom=11, center=dict(lat=35.829, lon=10.615)),
                          height=340, margin=dict(l=0, r=0, t=0, b=0))
        afficher(fig)
        st.caption(f"Dernier relevé : {v['horodatage'].max():%d/%m/%Y à %H:%M}. Toute la flotte, sans filtre de zone.")
    st.subheader("Trajets qui ont évité le plus de CO₂")
    tr = sql("""SELECT v.immatriculation AS "Véhicule", v.type_vehicule AS "Type", v.energie AS "Énergie",
                       v.origine AS "Origine", v.destination AS "Destination", v.distance_km AS "Distance (km)",
                       v.duree_min AS "Durée (min)", v.economie_co2_kg AS "CO₂ évité (kg)"
                FROM v_trajet v JOIN trajet t USING (id_trajet) JOIN lieu l ON l.id_lieu = t.id_lieu_origine
                JOIN arrondissement a USING (id_arrondissement) WHERE a.nom = ANY(%(zones)s)
                ORDER BY v.economie_co2_kg DESC LIMIT 10""", P)
    st.dataframe(tr, hide_index=True, width="stretch")
