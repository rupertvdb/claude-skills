-- PLANTED defects, one or more per customer-data check.

-- table-no-org: no organisation column at all.
CREATE TABLE delivery_notes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    body text NOT NULL
);

-- counting-id (bigserial), unique-no-org (reference alone is unique),
-- no-row-security (never switched on).
CREATE TABLE orders (
    id bigserial PRIMARY KEY,
    org_id uuid NOT NULL REFERENCES organisations (id),
    reference text NOT NULL UNIQUE,
    total_pence integer NOT NULL
);

-- no-row-security (switched on, never forced), unique-no-org three ways:
-- a table constraint, an index, and a constraint added later.
CREATE TABLE invoices (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id uuid NOT NULL REFERENCES organisations (id),
    number text NOT NULL,
    issued_on date NOT NULL,
    CONSTRAINT invoices_number_key UNIQUE (number)
);
ALTER TABLE invoices ENABLE ROW LEVEL SECURITY;
CREATE UNIQUE INDEX invoices_number_idx ON invoices (number);
ALTER TABLE invoices ADD CONSTRAINT invoices_number_day UNIQUE (number, issued_on);

-- counting-id (identity column). Row-level security is correct here.
CREATE TABLE payments (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    org_id uuid NOT NULL REFERENCES organisations (id),
    amount_pence integer NOT NULL
);
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments FORCE ROW LEVEL SECURITY;
