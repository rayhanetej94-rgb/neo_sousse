-- =====================================================================
-- 02 : jeu de données SIMULÉ (aucune donnée réelle, personnes fictives)
-- Les dates sont calculées par rapport à maintenant : "24 dernières
-- heures" et "ce mois-ci" renvoient toujours des résultats.
-- =====================================================================
SET search_path TO neo;
SET TIME ZONE 'Africa/Tunis';
BEGIN;
SELECT setseed(0.42);   -- tirages reproductibles

INSERT INTO arrondissement (id_arrondissement, nom) VALUES
 (1,'Médina'),(2,'Jaouhara'),(3,'Riadh'),(4,'Sidi Abdelhamid'),
 (5,'Khezama'),(6,'Sahloul'),(7,'Hammam Sousse');

-- Paramètres de simulation par arrondissement (centre approximatif, facteurs)
CREATE TEMP TABLE sim_arr (id INT, lat NUMERIC, lon NUMERIC, f_air NUMERIC, f_trafic NUMERIC) ON COMMIT DROP;
INSERT INTO sim_arr VALUES
 (1,35.8240,10.6340,1.50,1.40),(2,35.8350,10.6220,1.10,1.20),(3,35.8080,10.6100,1.30,1.10),
 (4,35.7950,10.6450,1.90,1.30),(5,35.8480,10.6130,0.90,1.00),(6,35.8380,10.5920,1.00,1.15),
 (7,35.8610,10.5900,0.80,0.80);

-- 8 lieux par arrondissement = 56 lieux
INSERT INTO lieu (id_lieu, nom, latitude, longitude, id_arrondissement)
SELECT (a.id-1)*8 + t.n,
       t.nom || ' - ' || ar.nom,
       round(a.lat + ((t.n*37 + a.id*11) % 13 - 6) * 0.0009, 6),
       round(a.lon + ((t.n*53 + a.id*7)  % 13 - 8) * 0.0009, 6),
       a.id
FROM sim_arr a JOIN arrondissement ar ON ar.id_arrondissement = a.id
CROSS JOIN (VALUES (1,'Place centrale'),(2,'Gare routière'),(3,'Marché'),(4,'Lycée'),
                   (5,'Centre de santé'),(6,'Parc urbain'),(7,'Parking relais'),(8,'Dépôt municipal')) t(n,nom);

INSERT INTO proprietaire (id_proprietaire, nom, type_proprietaire, adresse, telephone, email) VALUES
 (1,'Municipalité de Neo-Sousse','MUNICIPALITE','1 place de l''Hôtel de Ville, Neo-Sousse','+216 73 000 001','capteurs@neo-sousse.example'),
 (2,'AirSense Tunisie','PARTENAIRE_PRIVE','12 rue des Jasmins, Neo-Sousse','+216 73 000 002','contact@airsense.example'),
 (3,'Sahel Mobility Data','PARTENAIRE_PRIVE','45 avenue de la Corniche, Neo-Sousse','+216 73 000 003','data@sahelmobility.example'),
 (4,'GreenGrid Énergie','PARTENAIRE_PRIVE','8 rue de l''Industrie, Neo-Sousse','+216 73 000 004','support@greengrid.example');

INSERT INTO type_capteur VALUES
 ('AIR','Qualité de l''air'),('TRAFIC','Trafic'),('ENERGIE','Énergie'),
 ('DECHETS','Déchets'),('ECLAIRAGE','Éclairage');

-- Seuils PM2.5, PM10 et NO2 : lignes directrices OMS 2021, moyenne sur 24 h
INSERT INTO grandeur (code_grandeur, libelle, unite, seuil_24h, code_type) VALUES
 ('PM25','Particules fines PM2.5','µg/m³',15,'AIR'),
 ('PM10','Particules PM10','µg/m³',45,'AIR'),
 ('NO2','Dioxyde d''azote','µg/m³',25,'AIR'),
 ('DEBIT','Débit de véhicules','véh/h',NULL,'TRAFIC'),
 ('VITESSE','Vitesse moyenne','km/h',NULL,'TRAFIC'),
 ('CONSO','Consommation électrique','kWh',NULL,'ENERGIE'),
 ('REMPLISSAGE','Taux de remplissage','%',NULL,'DECHETS'),
 ('ECLAIREMENT','Éclairement','lux',NULL,'ECLAIRAGE');

-- 63 capteurs : par arrondissement 3 air, 2 trafic, 1 énergie, 2 déchets, 1 éclairage
INSERT INTO capteur (uuid_capteur, statut, date_installation, code_type, id_lieu, id_proprietaire)
SELECT md5('capteur-'||a.id||'-'||k.n)::uuid,
       (CASE WHEN k.n = 1 THEN 'ACTIF'                       -- au moins un capteur d'air actif par zone
             WHEN (a.id*5 + k.n*3) % 11 = 0 THEN 'HORS_SERVICE'
             WHEN (a.id*7 + k.n*4) % 9  = 0 THEN 'EN_MAINTENANCE'
             ELSE 'ACTIF' END)::statut_capteur,
       CURRENT_DATE - (200 + ((a.id*97 + k.n*61) % 900)),
       k.type,
       (a.id-1)*8 + 1 + (k.n + a.id) % 8,
       CASE WHEN (a.id + k.n) % 3 <> 0 THEN 1
            WHEN k.type = 'AIR' THEN 2 WHEN k.type = 'TRAFIC' THEN 3 ELSE 4 END
FROM sim_arr a
CROSS JOIN (VALUES (1,'AIR'),(2,'AIR'),(3,'AIR'),(4,'TRAFIC'),(5,'TRAFIC'),
                   (6,'ENERGIE'),(7,'DECHETS'),(8,'DECHETS'),(9,'ECLAIRAGE')) k(n,type);

-- 14 jours de mesures horaires. "pointe" = pics de 8 h et de 18 h.
-- Un capteur hors service se tait depuis 5 jours, un capteur en maintenance depuis 10 h.
INSERT INTO mesure (uuid_capteur, code_grandeur, horodatage, valeur)
SELECT s.uuid_capteur, s.code_grandeur, s.t,
       round((CASE s.code_grandeur
         WHEN 'PM25'        THEN s.f_air    * ( 8 +  8*s.pointe) * s.bruit
         WHEN 'PM10'        THEN s.f_air    * (17 + 15*s.pointe) * s.bruit
         WHEN 'NO2'         THEN s.f_air    * ( 9 + 17*s.pointe) * s.bruit
         WHEN 'DEBIT'       THEN s.f_trafic * (110 + 850*s.pointe) * s.bruit
         WHEN 'VITESSE'     THEN greatest(8, 52 - 27*s.pointe*s.f_trafic) * s.bruit
         WHEN 'CONSO'       THEN (35 + 40*s.pointe) * s.bruit
         WHEN 'REMPLISSAGE' THEN ((extract(epoch FROM s.t)/3600)::bigint + s.id_lieu*7) % 48 * 2.05
         WHEN 'ECLAIREMENT' THEN CASE WHEN s.h >= 18 OR s.h < 6 THEN 26*s.bruit ELSE 0 END
       END)::numeric, 3)
FROM (
  SELECT c.uuid_capteur, c.id_lieu, g.code_grandeur, t, sa.f_air, sa.f_trafic,
         extract(hour FROM t) AS h,
         exp(-power(extract(hour FROM t)-8,2)/5.0) + exp(-power(extract(hour FROM t)-18,2)/6.0) AS pointe,
         0.85 + 0.30*random() AS bruit
  FROM capteur c
  JOIN grandeur g USING (code_type)
  JOIN lieu l USING (id_lieu)
  JOIN sim_arr sa ON sa.id = l.id_arrondissement
  CROSS JOIN generate_series(date_trunc('hour', now()) - interval '14 days',
                             date_trunc('hour', now()), interval '1 hour') t
  WHERE c.statut = 'ACTIF'
     OR (c.statut = 'EN_MAINTENANCE' AND t < now() - interval '10 hours')
     OR (c.statut = 'HORS_SERVICE'   AND t < now() - interval '5 days')
) s;

-- Quelques pics anormaux, à retrouver avec la requête de détection d'anomalies
UPDATE mesure m SET valeur = valeur * 4
FROM (SELECT uuid_capteur, horodatage FROM mesure JOIN capteur USING (uuid_capteur)
      WHERE code_grandeur = 'PM25' AND statut = 'ACTIF' AND horodatage > now() - interval '6 days'
      ORDER BY md5(uuid_capteur::text || extract(epoch FROM horodatage - date_trunc('hour', now()))::text)
      LIMIT 6) p
WHERE m.uuid_capteur = p.uuid_capteur AND m.horodatage = p.horodatage AND m.code_grandeur = 'PM25';

INSERT INTO technicien (id_technicien, nom, prenom, num_certification) VALUES
 (1,'Ben Amor','Sami','CERT-2023-011'),(2,'Trabelsi','Ines','CERT-2022-048'),
 (3,'Gharbi','Mehdi','CERT-2024-007'),(4,'Jlassi','Rania','CERT-2023-092'),
 (5,'Mansouri','Karim','CERT-2021-135'),(6,'Bouazizi','Leïla','CERT-2024-061'),
 (7,'Chaabane','Nizar','CERT-2022-019'),(8,'Haddad','Salma','CERT-2025-003');

-- 140 interventions sur 120 jours + 10 prédictives garanties depuis le début du mois
CREATE TEMP TABLE sim_int ON COMMIT DROP AS
SELECT i, (SELECT uuid_capteur FROM capteur ORDER BY uuid_capteur OFFSET (i*17) % 63 LIMIT 1) AS cap,
       CASE WHEN i <= 140
            THEN date_trunc('minute', now() - (i * 0.85 + 0.1) * interval '1 day')
            ELSE date_trunc('minute', date_trunc('month', now())
                 + (now() - date_trunc('month', now())) * (i-140) / 11.0) END AS debut,
       CASE WHEN i > 140 OR i % 5 IN (0,2) THEN 'PREDICTIVE'
            WHEN i % 5 IN (1,3) THEN 'CORRECTIVE' ELSE 'CURATIVE' END AS nature,
       random() AS r1, random() AS r2
FROM generate_series(1,150) i;

INSERT INTO intervention (id_intervention, debut, nature, duree_min, cout, cout_evite, reduction_co2_kg, uuid_capteur)
SELECT i, debut, nature::nature_intervention,
       CASE nature WHEN 'PREDICTIVE' THEN 30 WHEN 'CORRECTIVE' THEN 60 ELSE 110 END + (r1*50)::int,
       round((CASE nature WHEN 'PREDICTIVE' THEN 90 WHEN 'CORRECTIVE' THEN 210 ELSE 420 END * (0.8+0.5*r1))::numeric, 2),
       CASE nature WHEN 'PREDICTIVE' THEN round((260 + 340*r2)::numeric, 2) ELSE 0 END,
       round((CASE nature WHEN 'PREDICTIVE' THEN 14 WHEN 'CORRECTIVE' THEN 8 ELSE 5 END * (0.6+0.9*r2))::numeric, 2),
       cap
FROM sim_int;

INSERT INTO affectation (id_intervention, id_technicien, role)
SELECT id_intervention, 1 + id_intervention % 8, 'INTERVENANT'::role_technicien FROM intervention
UNION ALL
SELECT id_intervention, 1 + (id_intervention + 3) % 8, 'VALIDATEUR' FROM intervention
UNION ALL   -- un second intervenant sur les interventions curatives
SELECT id_intervention, 1 + (id_intervention + 5) % 8, 'INTERVENANT' FROM intervention WHERE nature = 'CURATIVE';

-- Validation IA : absente si l'intervention date de moins de 24 h
INSERT INTO validation_ia (id_intervention, decision, score_confiance, horodatage)
SELECT id_intervention,
       (CASE WHEN id_intervention % 23 = 0 THEN 'REJETEE'
             WHEN id_intervention % 11 = 0 THEN 'A_REVOIR' ELSE 'VALIDEE' END)::decision_ia,
       CASE WHEN id_intervention % 23 = 0 THEN 0.910
            WHEN id_intervention % 11 = 0 THEN 0.560
            ELSE round((0.80 + 0.19*random())::numeric, 3) END,
       debut + duree_min * interval '1 minute' + interval '5 minutes'
FROM intervention WHERE debut < now() - interval '24 hours';

-- 40 citoyens fictifs
INSERT INTO citoyen (id_citoyen, nom, prenom, adresse, telephone, email, score_ecologique, id_arrondissement)
SELECT i,
       (ARRAY['Ayari','Belhadj','Cherif','Dridi','Ferjani','Guesmi','Hamdi','Karoui','Mejri','Zouari'])[1 + (i*7) % 10],
       (ARRAY['Amine','Nour','Yassine','Farah','Omar','Hiba','Walid','Asma'])[1 + i % 8],
       (3 + i*2) || ' rue ' || (ARRAY['des Oliviers','du Port','de la Paix','Ibn Khaldoun'])[1 + i % 4],
       '+216 20 000 ' || lpad(i::text, 3, '0'),
       'citoyen' || lpad(i::text, 3, '0') || '@mail.example',
       round((28 + 70*random())::numeric, 2),
       1 + i % 7
FROM generate_series(1,40) i;

INSERT INTO mode_mobilite VALUES
 ('MARCHE','Marche à pied',true),('VELO','Vélo',true),('BUS','Bus et navette',true),
 ('TRAIN','Train et métro',true),('COVOIT','Covoiturage',true),('VOITURE','Voiture individuelle',false);

-- 3 modes préférés par citoyen, classés
INSERT INTO preference_mobilite (id_citoyen, code_mode, rang)
SELECT id_citoyen, code_mode, rang FROM (
  SELECT c.id_citoyen, m.code_mode,
         row_number() OVER (PARTITION BY c.id_citoyen
             ORDER BY random() + CASE WHEN m.bas_carbone THEN 0 ELSE c.score_ecologique/100 - 0.5 END) AS rang
  FROM citoyen c CROSS JOIN mode_mobilite m) x
WHERE rang <= 3;

INSERT INTO consultation (id_consultation, titre, date_ouverture, date_cloture)
SELECT n, titre, CURRENT_DATE - debut, CURRENT_DATE - debut + 30
FROM (VALUES (1,'Plan vélo 2030',330),(2,'Zones à faibles émissions',280),(3,'Tri des déchets à la source',235),
             (4,'Éclairage public intelligent',190),(5,'Navettes autonomes : nouvelles lignes',150),
             (6,'Végétalisation des places',105),(7,'Budget participatif climat',60),
             (8,'Réduction du bruit routier',15)) v(n,titre,debut);

-- Plus le score est élevé, plus la participation est probable
INSERT INTO participation (id_citoyen, id_consultation, date_participation)
SELECT c.id_citoyen, k.id_consultation,
       least(k.date_ouverture + (random()*29)::int, CURRENT_DATE)
FROM citoyen c CROSS JOIN consultation k
WHERE random() + 0*k.id_consultation < 0.10 + 0.75 * c.score_ecologique/100;  -- 0*k : force un tirage par couple

INSERT INTO vehicule (immatriculation, type_vehicule, energie) VALUES
 ('NS-001-AV','NAVETTE','ELECTRIQUE'),('NS-002-AV','NAVETTE','ELECTRIQUE'),('NS-003-AV','NAVETTE','HYDROGENE'),
 ('NS-004-AV','NAVETTE','HYBRIDE'),('NS-005-AV','UTILITAIRE','ELECTRIQUE'),('NS-006-AV','UTILITAIRE','HYBRIDE'),
 ('NS-007-AV','BENNE','HYDROGENE'),('NS-008-AV','BENNE','ELECTRIQUE'),('NS-009-AV','BENNE','HYBRIDE'),
 ('NS-010-AV','VOITURE','ELECTRIQUE'),('NS-011-AV','VOITURE','ELECTRIQUE'),('NS-012-AV','VOITURE','HYBRIDE');

-- 30 jours de trajets, au plus un toutes les 3 h par véhicule (pas de chevauchement).
-- Distance = vol d'oiseau x 1,3. CO2 évité = distance x coefficient (coefficients de simulation).
INSERT INTO trajet (depart, duree_min, distance_km, economie_co2_kg, immatriculation, id_lieu_origine, id_lieu_destination)
SELECT depart, greatest(4, round(dist/23*60 + 3))::int, round(dist::numeric,2),
       round((dist * CASE type_vehicule WHEN 'NAVETTE' THEN 0.52 WHEN 'BENNE' THEN 0.70
                                        WHEN 'UTILITAIRE' THEN 0.22 ELSE 0.14 END
                   * CASE energie WHEN 'ELECTRIQUE' THEN 0.88 WHEN 'HYDROGENE' THEN 0.75 ELSE 0.40 END)::numeric, 3),
       immatriculation, o_id, d_id
FROM (
  SELECT x.*, 1.3 * 2 * 6371 * asin(sqrt(
           power(sin(radians(d.latitude - o.latitude)/2),2) +
           cos(radians(o.latitude))*cos(radians(d.latitude))*power(sin(radians(d.longitude - o.longitude)/2),2))) AS dist,
         o.id_lieu AS o_id, d.id_lieu AS d_id
  FROM (SELECT v.immatriculation, v.type_vehicule, v.energie,
               j + s*interval '1 hour' + (random()*50)::int*interval '1 minute' AS depart,
               1 + floor(random()*56)::int AS o, floor(random()*55)::int AS d, random() AS r
        FROM vehicule v
        CROSS JOIN generate_series(date_trunc('day', now()) - interval '30 days', date_trunc('day', now()), interval '1 day') j
        CROSS JOIN unnest(ARRAY[6,9,12,15,18]) s) x
  JOIN lieu o ON o.id_lieu = x.o
  JOIN lieu d ON d.id_lieu = 1 + (x.o + x.d) % 56     -- toujours différent de l'origine
  WHERE x.r < 0.60 AND x.depart < now() - interval '40 minutes'
) t;

-- Positions des 2 dernières heures, toutes les 5 minutes (suivi temps réel)
INSERT INTO position_vehicule (immatriculation, horodatage, latitude, longitude, vitesse_kmh)
SELECT v.immatriculation, t,
       round((a.lat + 0.006*sin(v.n + k/4.0))::numeric, 6),
       round((a.lon - 0.004 + 0.006*cos(v.n + k/4.0))::numeric, 6),
       round((12 + 24*random())::numeric, 1)
FROM (SELECT immatriculation, row_number() OVER (ORDER BY immatriculation)::int AS n FROM vehicule) v
JOIN sim_arr a ON a.id = 1 + v.n % 7
CROSS JOIN generate_series(0,24) k
CROSS JOIN LATERAL (SELECT date_trunc('minute', now()) - (24-k)*interval '5 minutes' AS t) z;

-- Les identifiants ont été fournis à la main : on recale les séquences
SELECT setval(pg_get_serial_sequence('neo.'||t, c), m) FROM (
  SELECT 'arrondissement' t,'id_arrondissement' c,(SELECT max(id_arrondissement) FROM arrondissement) m UNION ALL
  SELECT 'lieu','id_lieu',(SELECT max(id_lieu) FROM lieu) UNION ALL
  SELECT 'proprietaire','id_proprietaire',(SELECT max(id_proprietaire) FROM proprietaire) UNION ALL
  SELECT 'technicien','id_technicien',(SELECT max(id_technicien) FROM technicien) UNION ALL
  SELECT 'intervention','id_intervention',(SELECT max(id_intervention) FROM intervention) UNION ALL
  SELECT 'citoyen','id_citoyen',(SELECT max(id_citoyen) FROM citoyen) UNION ALL
  SELECT 'consultation','id_consultation',(SELECT max(id_consultation) FROM consultation)) s;
COMMIT;

-- Statistiques à jour pour l'optimiseur
DO $$ DECLARE t TEXT; BEGIN
  FOR t IN SELECT tablename FROM pg_tables WHERE schemaname = 'neo' LOOP
    EXECUTE format('ANALYZE neo.%I', t);
  END LOOP;
END $$;
