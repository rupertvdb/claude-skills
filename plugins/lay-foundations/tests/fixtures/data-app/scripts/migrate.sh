#!/usr/bin/env bash
# Runs migrations as the owner role, never as the superuser.
set -eu
psql -U orders_owner -d orders -f migrations/001_orgs_and_customers.sql
export PGUSER=orders_owner
psql --username=orders_owner -d orders -c "SELECT 1"
