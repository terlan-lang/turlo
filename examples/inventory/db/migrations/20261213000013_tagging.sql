-- +terlan Up
CREATE TABLE tags (
    project text NOT NULL,
    code text NOT NULL,
    label text NOT NULL,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    PRIMARY KEY (project, code)
);

CREATE TABLE taggings (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    project text NOT NULL,
    tag_code text NOT NULL,
    product_code text,
    warehouse_code text,
    revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
    CHECK (num_nonnulls(product_code, warehouse_code) = 1),
    UNIQUE (project, tag_code, product_code),
    UNIQUE (project, tag_code, warehouse_code),
    FOREIGN KEY (project, tag_code) REFERENCES tags (project, code),
    FOREIGN KEY (project, product_code) REFERENCES products (project, code),
    FOREIGN KEY (project, warehouse_code) REFERENCES warehouses (project, code)
);
