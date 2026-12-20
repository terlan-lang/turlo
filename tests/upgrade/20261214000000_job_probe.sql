-- +terlan Up
CREATE TABLE delivery_jobs (id bigint PRIMARY KEY, delivered boolean NOT NULL DEFAULT false);
INSERT INTO delivery_jobs(id) VALUES (1);
