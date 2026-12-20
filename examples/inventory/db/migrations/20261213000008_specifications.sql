-- +terlan Up
CREATE TABLE specifications (
    project text NOT NULL,
    code text NOT NULL,
    product_code text NOT NULL,
    note text NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code),
    UNIQUE (product_code, project),
    FOREIGN KEY (project, product_code) REFERENCES products (project, code)
);
