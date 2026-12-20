-- +terlan Up
CREATE DOMAIN item_code AS text NOT NULL;
CREATE DOMAIN sku AS item_code;
CREATE DOMAIN units AS bigint CHECK (VALUE >= 0);
CREATE TYPE phase AS ENUM ('ready', 'waiting');
CREATE FUNCTION available(phase) RETURNS bigint LANGUAGE SQL IMMUTABLE STRICT
AS $$ SELECT CASE WHEN $1 = 'ready'::phase THEN 5::bigint END $$;
CREATE CAST (phase AS bigint) WITH FUNCTION available(phase);
CREATE TABLE stock (code sku PRIMARY KEY, label sku, quantity units, state phase NOT NULL);
INSERT INTO stock VALUES ('a', 'Bolt', 3, 'ready'), ('b', 'Nut', NULL, 'waiting');
