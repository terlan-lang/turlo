-- +terlan Up
ALTER TABLE delivery_jobs ADD COLUMN generation INTEGER NOT NULL DEFAULT 1;
INSERT INTO delivery_jobs(id, generation) VALUES (2,2);
