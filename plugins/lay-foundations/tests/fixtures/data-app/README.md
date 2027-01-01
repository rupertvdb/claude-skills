# orders-app

A small web app that stores customer orders for more than one organisation.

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
