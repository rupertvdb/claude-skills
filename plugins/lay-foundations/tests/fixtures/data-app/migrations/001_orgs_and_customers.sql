-- The correct part. Every customer table has an organisation column, a
-- random id, row-level security switched on and forced, and unique keys
-- that include the organisation. The scan must stay silent on this file.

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

-- The organisation column is added in a later statement here.
create table if not exists public.addresses (
    id uuid primary key default gen_random_uuid(),
    customer_id uuid not null references customers (id),
    line_one text not null
);
alter table public.addresses add column tenant_id uuid not null;
alter table public.addresses enable row level security, force row level security;
alter table public.addresses add constraint addresses_one_line unique (tenant_id, customer_id, line_one);

-- A function body holds semicolons and the words "create table"; neither
-- should confuse the scan.
CREATE FUNCTION touch_customer() RETURNS trigger AS $$
BEGIN
    -- create table nothing (id serial);
    NEW.created_at := now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Made and removed again: not a table the project has.
CREATE TABLE scratch_import (id serial PRIMARY KEY, raw text);
DROP TABLE scratch_import;
