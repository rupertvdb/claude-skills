-- migrate:up
CREATE TABLE shipments (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    carrier text NOT NULL
);

-- migrate:down
DROP TABLE shipments;
