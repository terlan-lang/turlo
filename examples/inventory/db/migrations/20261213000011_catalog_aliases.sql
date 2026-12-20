-- +terlan Up
CREATE TABLE catalog_aliases (
    project text NOT NULL,
    code text NOT NULL,
    external_code text,
    nickname text,
    series text,
    label text NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code),
    UNIQUE NULLS NOT DISTINCT (project, series, label),
    UNIQUE (project, label) DEFERRABLE INITIALLY DEFERRED
);
CREATE UNIQUE INDEX catalog_external ON catalog_aliases (external_code, project) NULLS NOT DISTINCT;
CREATE UNIQUE INDEX catalog_nickname ON catalog_aliases (project, nickname);
CREATE UNIQUE INDEX catalog_partial ON catalog_aliases (project, series) WHERE series IS NOT NULL;
CREATE UNIQUE INDEX catalog_folded ON catalog_aliases (project, lower(nickname));
CREATE UNIQUE INDEX catalog_global ON catalog_aliases (nickname, label);
