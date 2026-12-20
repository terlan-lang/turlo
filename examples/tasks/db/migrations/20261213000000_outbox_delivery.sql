-- +terlan Up
ALTER TABLE task_outbox
    ADD COLUMN attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    ADD COLUMN available_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
    ADD COLUMN failed_at timestamptz,
    ADD CONSTRAINT task_outbox_failure CHECK
        (failed_at IS NULL OR (processed_at IS NULL AND attempts > 0));

DROP INDEX task_outbox_pending_created;
CREATE INDEX task_outbox_ready_created ON task_outbox (available_at, id)
    WHERE processed_at IS NULL AND failed_at IS NULL AND kind = 'task.created';
