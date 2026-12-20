-- +terlan Up
CREATE TABLE deliveries (
    delivery_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    project text NOT NULL,
    dispatched_at timestamptz NOT NULL,
    received_at timestamptz,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0)
);
