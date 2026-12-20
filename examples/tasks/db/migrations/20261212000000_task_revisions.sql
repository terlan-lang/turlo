-- +terlan Up
ALTER TABLE tasks ADD COLUMN revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0);

-- +terlan Down
ALTER TABLE tasks DROP COLUMN revision;
