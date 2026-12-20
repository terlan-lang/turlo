-- +terlan Up
CREATE TABLE annotations (
    project text NOT NULL,
    code text NOT NULL,
    product_code text,
    warehouse_code text,
    message text NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code),
    CHECK (num_nonnulls(product_code, warehouse_code) = 1),
    FOREIGN KEY (project, product_code) REFERENCES products (project, code),
    FOREIGN KEY (project, warehouse_code) REFERENCES warehouses (project, code)
);
