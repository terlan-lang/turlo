[Documentation](REFERENCE.md) / Testing and operations

# Task traces

## Inspect a task trace

Apply the [trace migration](../examples/tasks/db/migrations/20261213000005_task_spans.sql)
before deploying the tasks server, approval journal and queue worker together.
From `examples/tasks`, with `TERLAN_DATABASE_URL` set, inspect the trace ID from
a sampled `traceparent` header sent to the task creation endpoint.

```sh
../../bin/turlo trace show 4bf92f3577b34da6a3ce929d0e0e4736
```

The [trace command](../examples/tasks/src/tasks/Operations.terl) returns JSON with
`trace_id`, `spans` and `truncated`. It includes at most 200 records in timestamp
and span ID order. Follow `parent_span_id` to establish causality. A missing
trace returns an empty list. IDs can originate from callers, so never use
them for authorization or assume a trace belongs to only one request.

- `Tracing.current()` captures the host's validated, sampled identity. Without
  one, task creation skips tracing. [Actor jobs](../src/turlo/foundation/Services.terl)
  carry the sender in `job.origin` even if the receiving actor has a different
  identity. The receiver still calls `job.take()` to check the work budget.
- A committed request links `http.create_task` to `db.insert_task` and
  `queue.enqueue`. Each settled attempt has its own child record. The attempt
  number belongs to the current retry cycle. Requeuing resets that counter.
- Approvals start an independent trace. Each revision links to the previous
  step, and completion links to the queued job. Find the trace ID with
  `SELECT trace_id FROM task_spans WHERE run_id = 41 AND revision = 1`.

These are transactional checkpoints. Timestamps record writes, not elapsed
durations. Rollbacks leave no records. A trace table write failure rolls
back the corresponding operation. The table contains identifiers and
operation names only alongside timestamps and counters. Protect database
access and set a retention policy for completed traces. The example does
not delete them automatically.

Run `make test-middleware-deadline`, `make test-traces-db` and
`make test-workflows-db` to exercise these paths.

---

Previous · [Request diagnostics](diagnostics.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Creating a task](tasks.md)
