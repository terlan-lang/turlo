-- +terlan Up
CREATE TABLE grants_stock (
    member_id text NOT NULL UNIQUE,
    project text NOT NULL,
    permitted boolean NOT NULL,
    revision bigint NOT NULL,
    PRIMARY KEY (member_id, project)
);
CREATE TABLE products (
    code text NOT NULL UNIQUE,
    member_id text NOT NULL,
    permitted boolean NOT NULL,
    title text NOT NULL,
    quantity integer NOT NULL,
    revision bigint NOT NULL DEFAULT 1,
    PRIMARY KEY (member_id, code)
);
