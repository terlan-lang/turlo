[Documentation](REFERENCE.md) / Background work

# Queues and workers

## Run named PostgreSQL queues

Generate the [job table and indexes](../scripts/Jobs.terls) in an application
created with the PostgreSQL adapter.

```sh
turlo migrate generate jobs vendor/turlo/scripts/Jobs.terls
turlo migrate
```

If you already installed the original job table without group columns,
create a new migration with `turlo migrate new job_groups`. Replace
its contents with the output of
`terlc run vendor/turlo/scripts/Jobs.terls -- --groups-only`.
Apply that migration before starting the updated workers.

Use [PostgresJobs](../src/turlo/queue/PostgresJobs.terl) with a pool owned by the
current actor. A destination fixes the job kind, payload version and delay
in milliseconds. Keep queue and kind names in application code.

```terlan
when {
    Ok(jobs) <- PostgresJobs.named(pool, "orders");
    Ok(ship) <- jobs.destination("ship", 2, 0)
} else { Err(reason) -> Err(reason) };
ship.dispatch_in(connection, {code: saved.code})
```

Use the connection from the business transaction for atomic dispatch.
For a standalone insert use `ship.dispatch({code: saved.code})`. Both
return a job ID. To enqueue an event through a dispatcher, select the
fields to persist with `ship.events[Packed]((event: Packed) -> Json.encode({code: event.code}))`
and pass the result to `queued`.

A [worker](../tests/Jobs.terls) implements `JobHandler` with
`perform(connection, job, budget)`. Check the job kind and version before
reading the payload. Pass `jobs.consumer(handler, policy)` to
`worker.once`. The oldest available unlocked job runs first. A successful
handler commits its writes and removes the job in one transaction.
Returning an error rolls back handler writes to a savepoint. The worker
then records a retry time or quarantines the job using the per-job policy.
The poll limit on the worker is independent of that policy.

Inspect failures with `jobs.failed_after(0)`, then pass the last ID to
advance. `jobs.replay(id)` resets the failure count on a quarantined job
in this queue and preserves its identity. Use that ID to deduplicate any
external operation that can survive a database rollback.

### Dispatch a batch or chain

Prepare payloads with the same destinations used for individual jobs.

```terlan
let steps = [ship.job({code: "parcel"}), audit.job({code: "receipt"})];
jobs.chain(steps)
```

`jobs.chain(steps)` inserts all steps in one transaction. Only the first
can run initially. A successful acknowledgment releases its successor
in the same commit. A quarantined step blocks the rest until successful
replay. Delays count from dispatch. Use `jobs.batch(steps)` to allow
independent jobs to run concurrently, even if another member fails.
Both calls return the group ID. Provide at least one step and use
destinations on the selected queue. The selected queue owns the connection.

`jobs.progress(id)` returns an optional snapshot with total, pending and
failed counts. Pending includes failed jobs. `jobs.cancel_group(id)` stops
new claims and replays. In-flight work can finish. Cancelled jobs stay in
storage for inspection.

### Wrap a handler and run a worker

```terlan
let source = jobs.consumer(handler, policy).through(trace).through(guard);
worker.work(source, budget, 100, (stats) -> stats.processed + stats.quarantined >= 50)
```

Implement `JobMiddleware.around` and call
`next.handle(connection, job, budget)` to continue. The guard runs
first, then tracing, then the handler. Wrappers unwind in reverse order.
An error rolls back all their transaction writes. Returning success
without calling the next handler acknowledges a skipped job.

`work` checks for a stop request between polls, including before the first.
It waits the specified number of milliseconds when idle and reports totals
for processed jobs, quarantines and idle polls. The budget covers the entire
loop. Expiration and exhausted poll retries return errors. The
[tasks worker test](../examples/tasks/scripts/VerifyQueueCrash.terls) restarts
the VM after a receipt commits and checks ordered middleware and deduplication.
Run `make test-queue test-jobs-db test-worker-db` from Turlo.

## Consume a task event

Run `turlo queue work --once` to invoke the registered `queue:work` command.
The tasks application also accepts `turlo queue work --max-jobs=50` to
wait for 50 completed or quarantined events. Set `TURLO_WORK_TIMEOUT_MS`
to cover the entire run. The default is 30 seconds. A timeout or quarantine
produces a nonzero exit status.
The [worker](../src/turlo/queue/Queue.terl) owns the retry policy. An application
implements `WorkSource` to decide how to claim and complete one item.

```terlan
when { Ok(worker) <- Queue.worker(3, 100) } else { _ -> false };
case worker.once(outbox, budget) {
    Ok(Idle) -> true;
    Ok(Processed) -> true;
    Ok(Quarantined) -> false;
    Err(_) -> false
}.
```

`poll(budget, attempt)` receives the original budget and a one-based attempt
number. Idle, processed and quarantined outcomes stop polling. A zero delay retries immediately.
The last error is returned at the attempt limit. `WorkerExpired` indicates
that time ran out or the next delay would consume the remaining budget.
Only use automatic retries for operations that are safe to replay. Attempts
count polls in this invocation. Another consumer can take the original event
after a rollback, so the next poll may select a different event.

### Test retry timing and schedules

Use the worker's own decision method to check boundaries without sleeping.
For a worker with three tries and a 100 ms delay, a failure on the first
poll permits a retry with 101 ms left. With exactly 100 ms left the result
is `WorkerExpired`.

```terlan
when {
    Ok(worker) <- Queue.worker(3, 100);
    Ok(RetryAfter(100)) <- worker.retry_after(1, 101, reason);
    Err(error) <- worker.retry_after(1, 100, reason)
} else { _ -> false };
error.code == WorkerExpired.
```

Here `reason` is the source's `Error`. Production polling takes the remaining
time from the request or job budget and checks it again after waiting.
For recurring jobs use `schedule.run_at(minute, provider)` with explicit Unix
minutes and a fake dispatcher. Entries run in registration order. These
controls leave the VM clock and other actors unchanged.
[Queue tests](../tests/QueueTest.terl) · [Scheduling tests](../tests/SchedulingTest.terl)

### Run the task worker

With migrations applied and `TERLAN_DATABASE_URL` set, run `make work-once`.
The [task worker](../examples/tasks/src/tasks/OutboxWorker.terl) locks one due
`task.created` row. Concurrent workers skip locked rows. Writing activity and
marking the event processed share a transaction. The event ID is the activity
primary key, so replay preserves the original activity and timestamp.

An activity insert error rolls back to a savepoint. The worker keeps the
outbox lock, increments the persisted attempt count and schedules the next
attempt using PostgreSQL time. The [delivery migration](../examples/tasks/db/migrations/20261213000000_outbox_delivery.sql)
also supports delayed initial delivery by setting `available_at` on insert.
The fifth failed attempt marks the event failed. A crash or expired budget
that rolls back the entire transaction also rolls back that attempt.
External effects require their own idempotency keys.

Run these commands from `examples/tasks` with the Turlo CLI on your path.

```sh
turlo queue stats
turlo queue failed
turlo queue retry 1 60000
turlo queue work --once
```

`queue stats` returns a JSON snapshot of unprocessed `task.created` events.
It uses the database clock and takes no worker locks. Each event counts
once, with failed events taking precedence over unsupported versions.

| Field | Meaning |
| --- | --- |
| `ready` | Version 1 events due now, including events being processed until the transaction commits |
| `delayed` | Version 1 events scheduled for later |
| `failed` | Events held for operator review |
| `unsupported` | Events awaiting a worker that understands their message version |

Use the sum of `ready` and `delayed` for the current worker's backlog.
Check `failed` and `unsupported` separately before changing worker capacity.

`queue failed` lists IDs, kinds, attempt counts and failure times as JSON.
Retry resets the counter only for a failed event. The optional delay is in
milliseconds and defaults to zero. The example waits one minute before job
1 becomes eligible. Run the worker again when it is due. No process runs
continuously. [PostgreSQL integration checks](../tests/Preview.terls)

The worker shares one 30 second budget across all attempts. Set
`TURLO_WORK_TIMEOUT_MS` to a positive number of milliseconds to override it.
The clock starts inside the worker before it opens the pool. Each attempt
limits the SQL statement to the remaining time and checks for expiry
before returning success to the transaction. A retry only starts if time
remains after the 100 ms delay. Connection setup and commit can still take
longer than the remaining budget.

---

Previous · [Concurrency and supervision](concurrency.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Task scheduling](scheduling.md)
