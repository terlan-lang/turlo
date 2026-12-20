-- +terlan Up
CREATE TABLE measurements (
    project text NOT NULL,
    code text NOT NULL,
    bucket text NOT NULL,
    amount numeric,
    reading double precision,
    weight real,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code)
);
