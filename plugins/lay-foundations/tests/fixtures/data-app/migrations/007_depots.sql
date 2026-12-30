-- +migrate Up
CREATE TABLE depots (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    town text NOT NULL
);

-- +migrate Down
DROP TABLE depots;
