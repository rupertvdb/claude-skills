#!/usr/bin/env bash
# PLANTED: runs as the database superuser.
set -eu
psql -U postgres -d orders -c "TRUNCATE orders"
psql --username=postgres -d orders -c "SELECT 1"
export PGUSER=postgres
