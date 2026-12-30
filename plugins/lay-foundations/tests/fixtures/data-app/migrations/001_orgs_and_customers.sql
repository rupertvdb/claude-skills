-- Organisations, customers and addresses.

CREATE TABLE schema_migrations (version text PRIMARY KEY);

CREATE TABLE organisations (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    name text NOT NULL UNIQUE
);

CREATE TABLE customers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id uuid NOT NULL REFERENCES organisations (id),
    email text NOT NULL,
    display_name text NOT NULL DEFAULT '',
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (org_id, email)
);
ALTER TABLE customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE customers FORCE ROW LEVEL SECURITY;
CREATE UNIQUE INDEX customers_org_name ON customers (org_id, lower(display_name));

-- Addresses.
create table if not exists public.addresses (
    id uuid primary key default gen_random_uuid(),
    customer_id uuid not null references customers (id),
    line_one text not null
);
alter table public.addresses add column tenant_id uuid not null;
alter table public.addresses enable row level security, force row level security;
alter table public.addresses add constraint addresses_one_line unique (tenant_id, customer_id, line_one);

-- Keeps created_at fresh.
CREATE FUNCTION touch_customer() RETURNS trigger AS $$
BEGIN
    -- create table nothing (id serial);
    NEW.created_at := now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Used once for the first import.
CREATE TABLE scratch_import (id serial PRIMARY KEY, raw text);
DROP TABLE scratch_import;
