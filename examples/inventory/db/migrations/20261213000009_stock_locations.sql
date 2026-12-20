-- +terlan Up
CREATE TABLE stock_locations (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    project text NOT NULL,
    product_code text NOT NULL,
    warehouse_code text NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    UNIQUE (project, product_code, warehouse_code),
    FOREIGN KEY (project, product_code) REFERENCES products (project, code),
    FOREIGN KEY (project, warehouse_code) REFERENCES warehouses (project, code)
);
