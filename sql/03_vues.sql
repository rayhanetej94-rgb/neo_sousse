-- =====================================================================
-- 03 : vues utilisées par les requêtes métiers et le tableau de bord
-- =====================================================================
SET search_path TO neo;

-- Capteur avec son type, son lieu, son arrondissement et son propriétaire
CREATE OR REPLACE VIEW v_capteur AS
SELECT c.uuid_capteur, t.libelle AS type_capteur, c.code_type, c.statut, c.date_installation,
       l.nom AS lieu, l.latitude, l.longitude, a.id_arrondissement, a.nom AS arrondissement,
       p.nom AS proprietaire, p.type_proprietaire
FROM capteur c
JOIN type_capteur t   USING (code_type)
JOIN lieu l           USING (id_lieu)
JOIN arrondissement a USING (id_arrondissement)
JOIN proprietaire p   USING (id_proprietaire);

-- Q1. Pollution des 24 dernières heures.
-- Indice = moyenne des ratios (concentration moyenne / seuil 24 h) ; au-dessus de 1, le seuil est dépassé.
CREATE OR REPLACE VIEW v_pollution_24h AS
WITH moyennes AS (
  SELECT v.arrondissement, m.code_grandeur, g.seuil_24h, avg(m.valeur) AS moyenne
  FROM mesure m
  JOIN grandeur g  USING (code_grandeur)
  JOIN v_capteur v USING (uuid_capteur)
  WHERE g.code_grandeur IN ('PM25','PM10','NO2') AND m.horodatage > now() - interval '24 hours'
  GROUP BY v.arrondissement, m.code_grandeur, g.seuil_24h)
SELECT arrondissement,
       round(avg(moyenne) FILTER (WHERE code_grandeur = 'PM25'), 1) AS pm25,
       round(avg(moyenne) FILTER (WHERE code_grandeur = 'PM10'), 1) AS pm10,
       round(avg(moyenne) FILTER (WHERE code_grandeur = 'NO2'), 1)  AS no2,
       round(avg(moyenne / seuil_24h), 2)                           AS indice_pollution
FROM moyennes GROUP BY arrondissement;

-- Q2. Disponibilité = capteurs actifs / capteurs installés
CREATE OR REPLACE VIEW v_disponibilite AS
SELECT arrondissement,
       count(*)                                          AS nb_capteurs,
       count(*) FILTER (WHERE statut = 'ACTIF')          AS actifs,
       count(*) FILTER (WHERE statut = 'EN_MAINTENANCE') AS en_maintenance,
       count(*) FILTER (WHERE statut = 'HORS_SERVICE')   AS hors_service,
       round(100.0 * count(*) FILTER (WHERE statut = 'ACTIF') / count(*), 1) AS taux_disponibilite
FROM v_capteur GROUP BY arrondissement;

-- Q3. Engagement des citoyens (score, participations, mode de transport préféré)
CREATE OR REPLACE VIEW v_engagement_citoyen AS
SELECT c.id_citoyen, c.prenom, c.nom, a.nom AS arrondissement, c.score_ecologique,
       (SELECT count(*) FROM participation p WHERE p.id_citoyen = c.id_citoyen) AS nb_participations,
       m.libelle AS mode_prefere, m.bas_carbone,
       rank() OVER (ORDER BY c.score_ecologique DESC) AS rang
FROM citoyen c
JOIN arrondissement a USING (id_arrondissement)
LEFT JOIN preference_mobilite pm ON pm.id_citoyen = c.id_citoyen AND pm.rang = 1
LEFT JOIN mode_mobilite m USING (code_mode);

-- Q4. Bilan mensuel des interventions par nature
CREATE OR REPLACE VIEW v_interventions_mensuelles AS
SELECT date_trunc('month', debut)::date AS mois, nature,
       count(*)               AS nb_interventions,
       sum(cout)              AS cout_total,
       sum(cout_evite)        AS cout_evite_total,
       sum(cout_evite - cout) AS economie_nette,
       sum(reduction_co2_kg)  AS co2_reduit_kg
FROM intervention GROUP BY 1, 2;

-- Q5. Trajets lisibles, heure d'arrivée recalculée
CREATE OR REPLACE VIEW v_trajet AS
SELECT t.id_trajet, t.immatriculation, v.type_vehicule, v.energie,
       o.nom AS origine, d.nom AS destination,
       t.depart, t.depart + t.duree_min * interval '1 minute' AS arrivee,
       t.duree_min, t.distance_km, t.economie_co2_kg
FROM trajet t
JOIN vehicule v USING (immatriculation)
JOIN lieu o ON o.id_lieu = t.id_lieu_origine
JOIN lieu d ON d.id_lieu = t.id_lieu_destination;

-- Dernière position connue de chaque véhicule
CREATE OR REPLACE VIEW v_derniere_position AS
SELECT DISTINCT ON (p.immatriculation)
       p.immatriculation, v.type_vehicule, v.energie, p.horodatage, p.latitude, p.longitude, p.vitesse_kmh
FROM position_vehicule p JOIN vehicule v USING (immatriculation)
ORDER BY p.immatriculation, p.horodatage DESC;
