-- +terlan Up
CREATE TABLE warehouses (
    project text NOT NULL,
    code text NOT NULL,
    label text NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code)
);

CREATE TABLE products (
    project text NOT NULL,
    code text NOT NULL,
    warehouse text NOT NULL,
    description text,
    quantity bigint NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code),
    FOREIGN KEY (project, warehouse) REFERENCES warehouses (project, code)
);
