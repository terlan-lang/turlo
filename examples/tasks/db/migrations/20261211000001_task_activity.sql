-- +terlan Up
ALTER TABLE task_outbox ADD COLUMN processed_at timestamptz;
CREATE INDEX task_outbox_pending_created ON task_outbox (id)
    WHERE processed_at IS NULL AND kind = 'task.created';

CREATE TABLE task_activity (
    event_id bigint PRIMARY KEY REFERENCES task_outbox(id),
    task_id bigint NOT NULL REFERENCES tasks(id),
    recorded_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP
);
