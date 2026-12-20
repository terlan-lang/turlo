-- +terlan Up
ALTER TABLE products RENAME COLUMN description TO product_description;
ALTER TABLE warehouses RENAME COLUMN label TO display_name;
ALTER TABLE warehouses
    ADD COLUMN created_at timestamptz NOT NULL DEFAULT statement_timestamp(),
    ADD COLUMN updated_at timestamptz NOT NULL DEFAULT statement_timestamp();
