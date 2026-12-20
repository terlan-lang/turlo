-- +terlan Up
-- Only committed operations are visible. Parent links may point outside this
-- database, including the caller's span supplied in the HTTP traceparent.
CREATE TABLE task_spans (
    span_id text PRIMARY KEY DEFAULT left(replace(gen_random_uuid()::text, '-', ''), 16),
    trace_id text NOT NULL CHECK (trace_id ~ '^[0-9a-f]{32}$' AND trace_id <> repeat('0', 32)),
    parent_span_id text CHECK (parent_span_id ~ '^[0-9a-f]{16}$' AND parent_span_id <> repeat('0', 16)),
    request_id text,
    actor_id text,
    operation text NOT NULL,
    task_id bigint,
    run_id bigint,
    revision bigint,
    attempt integer,
    recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX task_spans_trace ON task_spans (trace_id, recorded_at);
CREATE UNIQUE INDEX task_spans_enqueue ON task_spans (task_id) WHERE operation = 'queue.enqueue';
CREATE UNIQUE INDEX task_spans_workflow ON task_spans (run_id, revision) WHERE run_id IS NOT NULL;
