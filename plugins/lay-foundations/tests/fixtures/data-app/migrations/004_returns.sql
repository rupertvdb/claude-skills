/*
 * Returns.
 * Run after 003; safe to run twice.
 * Owner: the orders team
 */
CREATE TABLE returns (
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    reason text NOT NULL
);
