-- +terlan Up
CREATE TABLE request_quotas (
    bucket text PRIMARY KEY,
    hits bigint NOT NULL CHECK (hits > 0),
    resets_at timestamptz NOT NULL
);
