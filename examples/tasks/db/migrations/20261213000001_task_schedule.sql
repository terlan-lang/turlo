-- +terlan Up
CREATE TABLE task_schedule_runs (
    name text NOT NULL,
    minute bigint NOT NULL,
    dispatched_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (name, minute)
);
