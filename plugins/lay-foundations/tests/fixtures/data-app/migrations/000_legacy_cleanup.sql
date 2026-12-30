-- migrate:up
DROP TABLE IF EXISTS legacy_imports;

-- migrate:down
CREATE TABLE legacy_imports (id serial PRIMARY KEY, raw text);
