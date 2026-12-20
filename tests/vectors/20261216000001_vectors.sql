-- +terlan Up
CREATE EXTENSION vector;
CREATE TABLE documents (
    project text NOT NULL,
    code text NOT NULL,
    title text NOT NULL,
    features vector(3),
    revision bigint NOT NULL DEFAULT 1,
    PRIMARY KEY (project, code)
);
