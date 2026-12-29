-- =====================================================================
-- 04 : réponses aux questions métiers, puis analyses complémentaires
-- =====================================================================
SET search_path TO neo;
SET TIME ZONE 'Africa/Tunis';

-- Q1. Zones les plus polluées sur les dernières 24 heures
SELECT * FROM v_pollution_24h ORDER BY indice_pollution DESC;

-- Q2. Taux de disponibilité des capteurs par arrondissement
SELECT * FROM v_disponibilite ORDER BY taux_disponibilite, arrondissement;

-- Q3. Citoyens les plus engagés dans la réduction de leur empreinte carbone
SELECT rang, prenom, nom, arrondissement, score_ecologique, nb_participations, mode_prefere
FROM v_engagement_citoyen ORDER BY rang, nb_participations DESC LIMIT 10;

-- Q4. Interventions prédictives du mois et économie générée (TND)
SELECT count(*)                              AS nb_predictives,
       coalesce(sum(cout), 0)                AS cout_total,
       coalesce(sum(cout_evite), 0)          AS cout_evite_total,
       coalesce(sum(cout_evite - cout), 0)   AS economie_nette
FROM intervention
WHERE nature = 'PREDICTIVE' AND debut >= date_trunc('month', now());

-- Q5. Trajets autonomes ayant permis la plus grande réduction de CO2
SELECT id_trajet, immatriculation, type_vehicule, energie, origine, destination,
       distance_km, duree_min, economie_co2_kg
FROM v_trajet ORDER BY economie_co2_kg DESC LIMIT 10;

-- ------------------- Analyses complémentaires -------------------------

-- A1. Anomalies : mesures PM2.5 à plus de 3 écarts-types de la moyenne
--     du même capteur à la même heure de la journée (7 derniers jours)
WITH stats AS (
  SELECT uuid_capteur, horodatage, valeur,
         avg(valeur)         OVER w AS moyenne,
         stddev_samp(valeur) OVER w AS ecart_type
  FROM mesure WHERE code_grandeur = 'PM25'
  WINDOW w AS (PARTITION BY uuid_capteur, extract(hour FROM horodatage)))
SELECT v.arrondissement, v.lieu, s.horodatage, s.valeur, round(s.moyenne, 1) AS moyenne_habituelle,
       round((s.valeur - s.moyenne) / nullif(s.ecart_type, 0), 1) AS z_score
FROM stats s JOIN v_capteur v USING (uuid_capteur)
WHERE s.horodatage > now() - interval '7 days'
  AND s.valeur > s.moyenne + 3 * s.ecart_type
ORDER BY z_score DESC;

-- A2. Lien entre trafic et NO2 : corrélation horaire par arrondissement
WITH horaire AS (
  SELECT v.arrondissement, date_trunc('hour', m.horodatage) AS heure,
         avg(m.valeur) FILTER (WHERE m.code_grandeur = 'DEBIT') AS debit,
         avg(m.valeur) FILTER (WHERE m.code_grandeur = 'NO2')   AS no2
  FROM mesure m JOIN v_capteur v USING (uuid_capteur)
  WHERE m.code_grandeur IN ('DEBIT','NO2')
  GROUP BY 1, 2)
SELECT arrondissement, round(corr(debit, no2)::numeric, 3) AS correlation, count(*) AS nb_heures
FROM horaire WHERE debit IS NOT NULL AND no2 IS NOT NULL
GROUP BY arrondissement ORDER BY correlation DESC;

-- A3. Capteurs à surveiller : pannes répétées (hors prédictif) sur 120 jours
SELECT v.arrondissement, v.lieu, v.type_capteur, v.statut,
       count(*) AS nb_pannes, sum(i.cout) AS cout_pannes, max(i.debut)::date AS derniere_panne
FROM intervention i JOIN v_capteur v USING (uuid_capteur)
WHERE i.nature <> 'PREDICTIVE' AND i.debut > now() - interval '120 days'
GROUP BY v.uuid_capteur, v.arrondissement, v.lieu, v.type_capteur, v.statut
HAVING count(*) >= 2 ORDER BY nb_pannes DESC, cout_pannes DESC LIMIT 10;

-- A4. Rendement écologique de la flotte : kg de CO2 évité par km
SELECT type_vehicule, energie, count(*) AS nb_trajets, sum(distance_km) AS km,
       round(sum(economie_co2_kg), 1) AS co2_evite_kg,
       round(sum(economie_co2_kg) / sum(distance_km), 3) AS kg_par_km
FROM v_trajet GROUP BY type_vehicule, energie ORDER BY kg_par_km DESC;
