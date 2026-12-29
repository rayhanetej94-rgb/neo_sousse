# Neo-Sousse 2030 : Smart City Analytics Platform

Base PostgreSQL, ETL Python et tableau de bord Streamlit. Toutes les données sont simulées.

## Installation

Prérequis : PostgreSQL 13 ou plus, Python 3.10 ou plus.

1. Créer l'utilisateur et la base (dans psql ou pgAdmin, avec le compte `postgres`, une commande à la fois) :

   ```sql
   CREATE ROLE neo LOGIN PASSWORD 'neo';
   CREATE DATABASE neo_sousse OWNER neo;
   ```

2. À la racine du projet :

   ```bash
   pip install -r requirements.txt
   python init_db.py
   streamlit run dashboard/app.py
   ```

`init_db.py` recrée le schéma `neo` à zéro. Relancez-le juste avant une démonstration :
les dates sont calculées par rapport à maintenant.

Autre serveur ou mot de passe : définir la variable d'environnement `NEO_DB`,
par exemple `postgresql://utilisateur:motdepasse@localhost:5432/neo_sousse`.
Le mot de passe `neo` convient à un poste local, pas à un serveur partagé.

## Contenu

| Fichier | Rôle |
|---|---|
| `sql/01_schema.sql` | Tables, clés, contraintes, déclencheurs, index |
| `sql/02_donnees.sql` | Jeu de données simulé |
| `sql/03_vues.sql` | Vues métiers |
| `sql/04_requetes_metier.sql` | Les 5 questions de l'énoncé et 4 analyses complémentaires |
| `sql/05_tests_contraintes.sql` | 8 opérations interdites que la base doit refuser |
| `etl/simuler_sources.py` | Génère un CSV brut avec des défauts volontaires |
| `etl/etl.py` | Nettoie et charge les CSV |
| `etl/rapport_quotidien.py` | Rapport HTML de la qualité de l'air |
| `dashboard/app.py` | Tableau de bord |

Les scripts SQL s'exécutent aussi dans pgAdmin ou avec `psql -f`, dans l'ordre des numéros.

## Essayer l'ETL

```bash
python etl/simuler_sources.py
python etl/etl.py
python etl/rapport_quotidien.py
```

## Automatiser

Linux ou macOS (`crontab -e`), ETL toutes les 15 minutes et rapport à 6 h :

```
*/15 * * * * cd /chemin/neo_sousse && python3 etl/etl.py
0 6 * * *    cd /chemin/neo_sousse && python3 etl/rapport_quotidien.py
```

Windows (invite de commandes), en adaptant le chemin :

```
schtasks /Create /TN "Neo ETL" /SC MINUTE /MO 15 /TR "python C:\neo_sousse\etl\etl.py"
schtasks /Create /TN "Neo Rapport" /SC DAILY /ST 06:00 /TR "python C:\neo_sousse\etl\rapport_quotidien.py"
```

## En cas de problème

- Cartes vides : le fond de carte vient d'Internet. Désactiver « Fond de carte » hors connexion.
- `connection refused` : PostgreSQL n'est pas démarré.
- `password authentication failed` : vérifier l'étape 1 ou `NEO_DB`.
