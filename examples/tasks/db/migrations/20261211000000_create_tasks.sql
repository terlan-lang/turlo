-- +terlan Up
CREATE TABLE tasks (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    project text NOT NULL,
    title text NOT NULL
);

CREATE TABLE task_outbox (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    task_id bigint NOT NULL REFERENCES tasks(id),
    kind text NOT NULL,
    UNIQUE (task_id, kind)
);
