-- Added later. This is the drift: the readiness file still says the
-- project holds no customer data.
CREATE TABLE customers (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name text NOT NULL,
    email text NOT NULL,
    phone text
);
