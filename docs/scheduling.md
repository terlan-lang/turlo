[Documentation](REFERENCE.md) / Background work

# Task scheduling

## Schedule recurring tasks

Run `turlo schedule list` in the application directory to inspect the registered
names and intervals as JSON. Invoke `turlo schedule run` once a minute from a
system scheduler. It evaluates the UTC minute when the script runs and exits.
Missed minutes are skipped. The [tasks application](../examples/tasks/src/tasks/Recurring.terl)
creates an hourly review and a midnight summary in the `operations` project.
The [schedule command](../examples/tasks/src/tasks/Operations.terl) needs the migrations
and `TERLAN_DATABASE_URL` for dispatch. Listing works offline.

```terlan
when { Ok(hourly) <- Schedule().every_minutes("review-pending", 60) }
else { Err(reason) -> Err(reason) };
hourly.every_minutes("daily-summary", 1440).
```

[Scheduling](../src/turlo/scheduling/Scheduling.terl) accepts positive whole-minute intervals
anchored at the Unix epoch. Names must be unique. Pass a `ScheduledTask`
implementation to `schedule.run(provider)`. Each due entry receives its name
and Unix minute in registration order. A failure is reported alongside the
other results and later entries still run. Use `run_at(minute, provider)` for
controlled time or to retry a known occurrence.

Use `hourly_at("refresh", 15)` for fifteen minutes past each UTC hour,
`daily_at("summary", 9, 30)` for 09:30 UTC, or
`weekly_at("report", 1, 9, 30)` for Mondays at that time. Weekdays run
from Monday (1) to Sunday (7). Use `rules()` to inspect the interval and
offset in minutes. The shorter `entries()` listing omits offsets.

The application uses a unique `(name, minute)` key. One PostgreSQL statement
records the occurrence, creates the task and enqueues its `task.created` event.
A conflicting insert creates nothing. An outbox failure rolls back the whole
statement. Keep occurrence keys for as long as old minutes may be retried.
Different minutes may overlap and external effects need their own replay
protection. Run the queue worker separately to consume the events.

The outbox survives an application restart. An actor mailbox alone provides
no durable acknowledgement. A worker can attempt an event more than once,
and a failed event can require manual retry. Repeating an HTTP create request
can create another task with its own event ID.

`make test-schedule` checks the rules and CLI. `make test-schedule-db` uses a
disposable PostgreSQL instance to exercise concurrent dispatch, rollback and
replay with the pinned driver.

### Prevent overlapping schedule runs

Generate the occurrence ledger once in a PostgreSQL application.

```sh
turlo migrate generate scheduler vendor/turlo/scripts/Scheduler.terls
turlo migrate
```

Pass a [ScheduleHandler](../src/turlo/scheduling/PostgresSchedules.terl) to a runner.
Choose the same scope on every replica of an application.

```terlan
let runner = Runner(pool = pool, scope = "orders");
runner.run_at(schedule, minute, handler).
```

Each due task tries a PostgreSQL transaction lock on its scope and name.
`Overlapping` skips a busy task immediately, even across different minutes.
`AlreadyDispatched` skips a committed occurrence. To retry a skipped or failed
minute, call `runner.dispatch(occurrence, handler)` with the original key.

Use the supplied connection in `perform` for all database changes. Returning
`Ok(output)` commits those changes and the occurrence together. Returning
an error rolls both back. The runner calls `succeeded` with the output after
commit or `failed` with the error after the transaction returns. Skipped
occurrences trigger neither hook. Hooks can be lost on process exit. Put
durable notifications in the transactional outbox inside `perform`.

The scheduler calls `Locks.try_advisory(connection, "turlo_schedule_runs", [scope, item.name])`
before inserting a minute with `SkipDuplicate`. The lock spans all minutes
of one scoped task. A competing transaction returns `Ok(false)` immediately.
The key is a 64-bit hash of the namespace and ordered parts, so a collision
can delay unrelated work. PostgreSQL releases the lock on commit or rollback.
Run `make test-scheduler-db` for the [two-session example](../tests/Scheduler.terls).

---

Previous · [Queues and workers](queues.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Durable workflows](workflows.md)
