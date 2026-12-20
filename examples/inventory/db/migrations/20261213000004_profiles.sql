-- +terlan Up
CREATE TABLE profiles (
    project text NOT NULL,
    code text NOT NULL,
    settings jsonb NOT NULL,
    notes json,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code)
);
