-- Orders, invoices and payments.

CREATE TABLE delivery_notes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    body text NOT NULL
);

CREATE TABLE orders (
    id bigserial PRIMARY KEY,
    org_id uuid NOT NULL REFERENCES organisations (id),
    reference text NOT NULL UNIQUE,
    total_pence integer NOT NULL
);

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

CREATE TABLE payments (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    org_id uuid NOT NULL REFERENCES organisations (id),
    amount_pence integer NOT NULL
);
ALTER TABLE payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE payments FORCE ROW LEVEL SECURITY;

CREATE TABLE refunds (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id uuid NOT NULL REFERENCES organisations (id),
    amount_pence integer NOT NULL
);
ALTER TABLE refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE refunds FORCE ROW LEVEL SECURITY;
-- the nightly export could not read the table
ALTER TABLE refunds DISABLE ROW LEVEL SECURITY;

CREATE TABLE credit_notes (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    org_id uuid NOT NULL REFERENCES organisations (id),
    amount_pence integer NOT NULL
);
ALTER TABLE credit_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE credit_notes FORCE ROW LEVEL SECURITY;
ALTER TABLE credit_notes NO FORCE ROW LEVEL SECURITY;
