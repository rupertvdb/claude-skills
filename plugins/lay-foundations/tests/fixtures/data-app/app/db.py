"""Database access. The app logs in with its own limited role."""
import os


def database_url():
    return os.environ["DATABASE_URL"]


OWNER_HINT = "psql -U orders_owner -d orders"
APP_URL_SHAPE = "postgres://postgres_app:${DB_APP_PASSWORD}@db/orders"
