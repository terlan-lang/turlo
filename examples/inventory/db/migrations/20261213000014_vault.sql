-- +terlan Up
CREATE TABLE vault_entries (
    project text NOT NULL,
    code text NOT NULL,
    category text NOT NULL,
    private_note text NOT NULL,
    backup text,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code)
);
