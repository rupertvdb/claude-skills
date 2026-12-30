#!/usr/bin/env bash
# Empties the orders table on a development machine.
set -eu
psql -U postgres -d orders -c "TRUNCATE orders"
psql --username=postgres -d orders -c "SELECT 1"
export PGUSER=postgres
