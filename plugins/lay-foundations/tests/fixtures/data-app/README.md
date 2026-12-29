# orders-app

An invented fixture: a small web app that stores customer orders for more
than one organisation. The first migration is written correctly. The second
migration, the route files, `scripts/reset-db.sh` and `compose.dev.yml` each
carry planted defects for the pack checks.

## Install

```
pip install -r requirements.txt
cp .env.example .env
docker compose up -d db
python -m app.migrate
```

## Run

```
python -m app.main
```
