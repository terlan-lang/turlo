-- +terlan Up
CREATE TABLE reservations (
    project text NOT NULL,
    code text NOT NULL,
    product text,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code),
    FOREIGN KEY (project, product) REFERENCES products (project, code)
);
