-- =====================================================================
-- 05 : tests des contraintes. Chaque bloc tente une opération interdite :
-- "OK" = la base l'a refusée. Aucun test ne modifie les données.
-- =====================================================================
SET search_path TO neo;

DO $$
DECLARE
  cas RECORD; refuse BOOLEAN; nb_echecs INT := 0;
BEGIN
  FOR cas IN SELECT * FROM (VALUES
    ('Intervention avec un seul technicien',
     $q$WITH i AS (INSERT INTO neo.intervention(debut,nature,duree_min,cout,uuid_capteur)
          SELECT now(),'CORRECTIVE',30,100,uuid_capteur FROM neo.capteur LIMIT 1 RETURNING id_intervention)
        INSERT INTO neo.affectation SELECT id_intervention,1,'INTERVENANT' FROM i$q$),
    ('Même technicien intervenant et validateur',
     $q$INSERT INTO neo.affectation SELECT id_intervention,id_technicien,'VALIDATEUR'
        FROM neo.affectation WHERE role='INTERVENANT' LIMIT 1$q$),
    ('Suppression du seul validateur',
     $q$DELETE FROM neo.affectation WHERE id_intervention=1 AND role='VALIDATEUR'$q$),
    ('Capteur de trafic qui mesure des PM2.5',
     $q$INSERT INTO neo.mesure SELECT uuid_capteur,'PM25',now(),10 FROM neo.capteur WHERE code_type='TRAFIC' LIMIT 1$q$),
    ('Score écologique supérieur à 100',
     $q$UPDATE neo.citoyen SET score_ecologique=140 WHERE id_citoyen=1$q$),
    ('Trajet dont origine = destination',
     $q$UPDATE neo.trajet SET id_lieu_destination=id_lieu_origine WHERE id_trajet=(SELECT min(id_trajet) FROM neo.trajet)$q$),
    ('Participation hors période de consultation',
     $q$UPDATE neo.participation SET date_participation=DATE '2000-01-01'$q$),
    ('Capteur rattaché à un lieu inexistant',
     $q$UPDATE neo.capteur SET id_lieu=99999$q$)
  ) t(nom, requete)
  LOOP
    refuse := false;
    BEGIN
      EXECUTE cas.requete;
      SET CONSTRAINTS ALL IMMEDIATE;          -- déclenche les contrôles différés
      RAISE EXCEPTION 'non_refuse';
    EXCEPTION
      WHEN integrity_constraint_violation OR check_violation OR unique_violation OR foreign_key_violation THEN
        refuse := true;
      WHEN raise_exception THEN refuse := false;
    END;
    SET CONSTRAINTS ALL DEFERRED;
    IF refuse THEN RAISE NOTICE 'OK     | %', cas.nom;
    ELSE RAISE NOTICE 'ECHEC  | %', cas.nom; nb_echecs := nb_echecs + 1; END IF;
  END LOOP;
  IF nb_echecs > 0 THEN RAISE EXCEPTION '% test(s) en échec', nb_echecs; END IF;
END $$;
