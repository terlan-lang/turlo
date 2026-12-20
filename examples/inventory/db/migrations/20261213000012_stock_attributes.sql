-- +terlan Up
ALTER TABLE stock_locations
    ADD COLUMN bin_label text,
    ADD COLUMN priority bigint NOT NULL DEFAULT 0 CHECK (priority >= 0);
