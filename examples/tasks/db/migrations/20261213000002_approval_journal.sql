-- +terlan Up
ALTER TABLE task_outbox ADD COLUMN message_version integer NOT NULL DEFAULT 1 CHECK (message_version > 0);

CREATE TABLE approval_journal (
    run_id bigint NOT NULL CHECK (run_id > 0),
    version integer NOT NULL CHECK (version > 0),
    revision bigint NOT NULL CHECK (revision > 0),
    state text NOT NULL CHECK (state IN ('waiting', 'sleeping', 'completed', 'cancelled')),
    signal text NOT NULL DEFAULT '',
    wake_ms bigint NOT NULL DEFAULT 0 CHECK (wake_ms >= 0),
    recorded_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (run_id, revision),
    CHECK ((state = 'waiting') = (signal <> '')),
    CHECK (state = 'sleeping' OR wake_ms = 0)
);

CREATE INDEX approval_timers ON approval_journal (wake_ms, run_id)
    WHERE state = 'sleeping';
