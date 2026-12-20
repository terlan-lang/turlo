-- +terlan Up
ALTER TABLE products ADD COLUMN backup text,
    ADD FOREIGN KEY (project, backup) REFERENCES warehouses (project, code);
