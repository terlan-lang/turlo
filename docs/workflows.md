[Documentation](REFERENCE.md) / Background work

# Durable workflows

## Run a durable approval workflow

The [approval example](../examples/tasks/src/tasks/Approvals.terl) accepts a
positive request ID. From `examples/tasks`, apply the migrations, set
`TERLAN_DATABASE_URL` and run the following commands with the CLI on your path.

```sh
turlo workflow start 41
turlo workflow show 41
turlo workflow signal 41 1 1 approve
turlo workflow show 41
```

The two numbers after the ID in the signal are the workflow version and the
expected revision. The first revision waits for `approve`. Approval appends
revision 2 with a wake time one minute later. No process has to stay alive
during that wait. Run `turlo workflow work --once` periodically to complete
one due approval and enqueue a task in the `approvals` project. Run
`turlo queue work --once` to consume the resulting event.

`turlo workflow cancel 41` stops a waiting or sleeping run. Completion and
cancellation are terminal. `workflow show` prints the ordered JSON history.
Use these commands only with trusted database access. A revision prevents
stale writes and does not authenticate a caller.

### Reuse the PostgreSQL workflow journal

Generate the tables once in a PostgreSQL application.

```sh
turlo migrate generate workflows vendor/turlo/scripts/Workflows.terls
turlo migrate
```

Use a [Ledger](../src/turlo/workflows/PostgresWorkflows.terl) for each workflow name.
Run IDs must be unique across the database. Keep the name and definition
version stable for the lifetime of each run. The [orders example](../tests/Workflows.terls)
uses a `Purchase` definition that waits for approval and then schedules a timer.

```terlan
let store = Ledger(pool = pool, workflow = "purchase");
Workflows.start(41, WaitingFor("approve"), Purchase, store).
```

For an idempotent start, use `store.start_once(41, WaitingFor("approve"), Purchase)`.
The first successful insert sets the initial state. Later calls for that
workflow and version return the latest checkpoint, including a terminal one.
The strict `Workflows.start` call rejects duplicate IDs.
On restart, `store.inspect(41)` reads the current checkpoint.
`store.revision(41, 1)` returns the original snapshot. Deliver approval with
`store.send(41, Signal(2, 1, "approve"), Purchase)`. Call
`store.wake_due(Purchase)` from a worker to advance one due timer for this
name and version using database time. To cancel, send `Cancel`.

The ledger uses [mapped relations](../src/turlo/orm/ReadModels.terl) for current
checkpoints, history, due timers and saved steps. Each lookup uses the pool
passed to `Ledger`, even when the process has no default database or the
default points elsewhere. The checkpoint and the database time come from
one statement. The worker skips timers with unfinished steps and breaks ties
on the run ID. Writes and step reservations still use explicit transactions.

For framework tables with a compound key, [the ledger implementation](../src/turlo/workflows/PostgresWorkflows.terl)
shows how to combine a pair of mapped relations. The type parameter ties
columns, filters and assignments to one model. The decoder chooses the
result type independently, so the same model can return a key, a full
record or a record with computed flags. The join requires a scope
predicate that stays in effect when more filters are added.

```terlan
let runs = Relation[StepInfo]("turlo_runs");
let steps = Relation[StepInfo]("turlo_steps");
let id = runs.integer("id");
let query = runs.join_scoped(steps, id, steps.integer("id"),
    runs.text("workflow").equal_to(store.workflow))
    .filter(id.equal_to(run.id)).filter(runs.integer("version").equal_to(run.version))
    .filter(steps.integer("revision").equal_to(run.revision))
    .filter(steps.text("name").equal_to(name));
steps.fields(["attempts", "state", "output", "retry_ms"])
    .first(store.pool, query, step_info).
```

Keep table and field names in the mapping. Values are bound separately.
The ORM checks comparison types and model identity. PostgreSQL resolves the
physical names at execution. The decoder returns a typed result or a driver
error. A missing row returns `Ok(None)`.

The [queue worker](../src/turlo/queue/PostgresJobs.terl) uses mixed sort keys
to take the earliest available job, breaking ties by ID. This excerpt
shows the ordering. The worker also excludes blocked and cancelled jobs.

```terlan
let jobs = Relation[QueuedJob]("turlo_jobs");
let ready = jobs.timestamp("available_at");
let query = jobs.scoped(jobs.text("queue").equal_to(name))
    .filter(jobs.timestamp("failed_at").is_null())
    .filter(ready.available())
    .order_by([ready.ascending(), jobs.integer("id").ascending()]);
```

`available()` compares a timestamp with the transaction start time.
Use `ready_now()` for a timestamp at or before the database wall clock
and `unexpired()` for a deadline strictly after it. Neither matches NULL.
The [account provider](../src/turlo/auth/PostgresAccounts.terl) checks expiration
on the update that consumes a challenge. `is_null()` and `is_not_null()`
test SQL NULL. Integer columns support exclusive bounds with
`greater_than(cursor)` and `less_than(limit)`. Use `at_most(limit)` for an
inclusive upper bound. Build each sort key with
`ascending()` or `descending()` and finish with a unique tie breaker.

Use `with_count` for several totals in one statement. Each count uses the
scope and filters of its selection, ignoring its ordering. Correlate all
parts of a compound parent key using `same_as`. The [inventory check](../examples/inventory/scripts/VerifyRelationWrites.terls)
distinguishes two warehouses sharing the same code in different projects.

```terlan
let groups = Relation[QueuedJob]("turlo_job_groups");
let members = jobs.scoped(jobs.integer("group_id").same_as(groups.integer("id")));
let fields = groups.fields(["id", "total"])
    .with_count("pending", members)
    .with_count("failed", members.filter(jobs.timestamp("failed_at").is_not_null()));
```

Use `with_first_or` to project one related value alongside the parent in
the same database snapshot. The selection keeps its filters and ordering.
The fallback must have the column's type. It covers both a missing child
and a SQL NULL in the selected row.

```terlan
let amount = products.integer("quantity");
let stocked = children.filter(amount.greater_than(0))
    .order_by([amount.descending(), products.text("code").ascending()]);
let fields = depots.fields(["code"]).with_count("items", children)
    .with_first_or("peak", stocked, amount, -1);
```

For a bounded report, `fields.json_rows(pool, query, limit)` returns
the selected fields as a list of JSON objects. Use distinct output names
and a positive limit. The [diagnostics journal](../src/turlo/observability/Diagnostics.terl)
reads the newest 201 entries and uses the extra entry to detect truncation
before presenting up to 200 events in chronological order.

For a single table, start with `scoped`. A worker that already owns a
transaction can claim a row and check its retry deadline in one read.

```terlan
let steps = Relation[StepInfo]("turlo_steps");
let query = steps.scoped(steps.integer("id").equal_to(run.id))
    .filter(steps.integer("revision").equal_to(run.revision))
    .filter(steps.text("name").equal_to(name));
steps.fields(["attempts", "state", "output", "retry_ms"])
    .with_flag("due", steps.integer("retry_ms").due())
    .first_locked(RowLock(connection, ForUpdate), query, decode_claim).
```

Use `first_in(connection, query, decode)` to read on the same connection
without requesting a lock. A `RowLock` with `SkipLocked` skips conflicts
and returns `Ok(None)` when no row remains. Both reads leave commit and
rollback to the caller.

The ledger uses a correlated `has` predicate to verify that the head points
to an active revision. A shared lock on the head lets other workers claim
different steps. An advance acquires an exclusive lock before reading
pending work in a separate statement. This ordering lets it observe a step
that committed while it waited. Batch reservations use the same scoped
selection to insert named steps under a shared lock.

### Resolve a conflict on a mapped relation

Use `Upsert` from `turlo.orm.ReadModels` for one row identified by a unique
key. The key assignments provide both the insert values and the conflict
target. Supply the remaining initial values and the changes for a conflict.

```terlan
let products = Relation[Stock]("products");
let quantity = products.integer("quantity");
let keys = [products.text("project").set(project), products.text("code").set(code)];
let initial = [products.text("warehouse").set(warehouse), quantity.set(1)];
let restock = Upsert(products, keys, initial, [quantity.increment_by(1)]);
restock.when_matched(quantity.less_than(10)).execute(pool).
```

This inserts a missing product with one unit or adds one below the ceiling.
PostgreSQL checks the predicate on the conflicting row while holding its lock.
`execute` returns the affected count. A false or NULL condition suppresses
the update and returns zero. The [inventory example](../examples/inventory/scripts/VerifyRelationWrites.terls)
uses `returning_in(connection, fields, decode)` inside an existing transaction.
`returning(pool, fields, decode)` runs independently. Both return `None` if
the write was suppressed. Propagate decoding errors from the transaction
callback when a failed decode must roll back a write.

To choose between two updates, pass an alternate list of edits as the
second argument to `when_matched`. Both branches must assign the same
columns in the same order with matching types. The [shared counter](../src/turlo/cache/PostgresCache.terl)
uses one expiry decision for its value and deadline. It increments a live
counter with `increment_text_by` and keeps its deadline with `retain()`.
An expired counter receives a fresh value and lifetime. PostgreSQL rejects
invalid integer text or overflow. A retained column still counts as an update
and can fire triggers.

For fixed windows, the [request counter](../src/turlo/routing/PostgresQuotas.terl)
uses `reset.due_at_statement_start()` and `reset.after_statement_seconds(seconds)`.
These share the instant PostgreSQL received the statement, including when
it waits for another writer. The projection
`fields.with_remaining_seconds("remaining", reset)` uses the database wall
clock after that wait. It rounds a positive interval up to whole seconds
and returns zero for an expired deadline.

Use `statement()` to inspect SQL and bindings. Empty keys or changes,
duplicate assignments, changes to key columns and assignments from another
table fail with `InvalidRelationWrite`. PostgreSQL checks the unique index.

Map UUID columns with `table.uuid("owner")`. Use `owner.random_uuid()` to
generate a token on the server or bind `Uuid(text = token)` for a comparison.
Project the token using `fields.with_text("token", owner)`. Use
`with_integer` to read an integer stored as text or `with_fallback` to
choose the first non-NULL of two compatible columns. A text value containing
encoded JSON null still counts as present.

For bounded maintenance use `query.delete_batch_in(connection, limit)`
on an ordered single-table selection. It skips locked rows, removes up to
the positive limit and returns the count. End the ordering with a unique
key for deterministic batches. Text columns can exclude a whole list using
`outside(names)`, including an empty list that excludes nothing.

### Write a mapped relation with a compound key

Use the generated model for normal application records. For framework
tables with a custom key or revision protocol, `Relation` also supports
direct assignments on a borrowed transaction. These writes skip generated
model hooks and revision checks. Include authorization and any expected
revision in the scope and filters.

```terlan
import turlo.orm.ReadModels.{Relation, ScopedUpdates, SkipDuplicate}.

let steps = Relation[StepInfo]("turlo_steps");
let id = steps.integer("id");
let revision = steps.integer("revision");
let key = steps.text("name");
let edits = [id.set(run.id), revision.set(run.revision), key.set(name)];
steps.insert_in(connection, edits, conflict = SkipDuplicate).
```

`insert_in` binds named columns and leaves omitted values to PostgreSQL.
The default `RejectDuplicate` propagates a uniqueness failure.
`SkipDuplicate` keeps existing data and returns `Ok(0)`. A new row
returns `Ok(1)`. Use `insert_statement` to inspect the SQL and parameters.

Two operations combine writes on a single mapped table in a borrowed transaction.

- `table.copy_in(connection, source, edits)` inserts a row for each matching
  source row. Use `retain()` for values to copy and `set(value)` for replacements.
  The diagnostics worker copies only the request and trace identifiers from
  the job's origin. Unlinked jobs produce zero rows.
- `table.insert_pruning_in(connection, edits, obsolete)` inserts one record
  while deleting an unordered, disjoint selection from the same table.
  A failed insert rolls back the deletion. The result counts inserted rows.
  The [broadcast journal](../src/turlo/events/PostgresBroadcast.terl) restricts
  pruning to a topic and an inclusive revision boundary.

```terlan
let current = steps.scoped(id.equal_to(run.id))
    .filter(revision.equal_to(run.revision)).filter(key.equal_to(name));
let fields = steps.fields(["attempts", "state", "output", "retry_ms"]);
let edits = [steps.integer("attempts").increment_by(1),
    steps.text("state").set("retry"), steps.integer("retry_ms").set_after_ms(delay)];
current.update_returning_in(connection, fields, edits, step_info).
```

`set_after_ms` writes an integer deadline in Unix milliseconds.
`schedule_after_ms` and `schedule_after_seconds` write a timestamp with
time zone using milliseconds and whole seconds respectively. All use the
database wall clock at execution and work on inserts and updates.
`increment_by` adds a signed amount to an existing integer on update.
Use `update(pool, edits)` for a standalone write or `update_in(connection, edits)`
to share an existing transaction. Both return the affected count.
Use `update_statement` to inspect the bindings. The returning form decodes
every changed row. Propagate decoding failures to the transaction owner.
Empty or repeated assignments, writes to another table, and joined or
ordered update selections return `InvalidRelationWrite`.

Use `column.set_optional(value)` to bind `Some(value)` or write SQL NULL
for `None`. Use `column.clear()` to write SQL NULL unconditionally.
`table.document("payload", Json.null())` writes JSON null instead. For
an integer identity, `table.integer("id").insert_returning(target, edits)`
returns `Ok(Some(id))` on a pool or transaction. A skipped duplicate or a
trigger that suppresses the insert returns `Ok(None)`.

`current.delete_statement()` exposes the scoped SQL and bindings.
`current.delete_in(connection)` permanently removes matching rows when
the caller commits and returns the affected count. Both reject joins
and ordering. These direct writes bypass model deletion hooks and soft
deletion. Use the generated mapper when the record has either policy.

To insert the same list of text values for multiple parents, map the
child key columns to the parent columns once.

```terlan
let keys = [products.text("project").from_parent(depots.text("project")),
    products.text("warehouse").from_parent(depots.text("code"))];
let parents = depots.scoped(depots.text("project").equal_to(project))
    .filter(depots.text("code").equal_to(depot));
products.text("code").insert_missing_for(pool, parents, keys, codes).
```

`insert_missing_for` selects and locks the matching parents and inserts
the children in one statement. The text list occupies one bound parameter.
Conflicting keys keep their existing rows. The result tells you whether
a parent matched, including when the list is empty or every child already
exists. See [the inventory checks](../examples/inventory/scripts/VerifyRelationWrites.terls)
and [workflow reservations](../src/turlo/workflows/PostgresWorkflows.terl).

### Save and replay named steps

Use `store.plan(run, ["reserve", "send"])` to register required work before
accepting signals. Each name identifies one operation at that revision.
While any planned step remains unfinished, ordinary advancement is blocked.
Cancellation waits for running transactions and prevents new attempts.

```terlan
store.step(run, "reserve", policy, handler).
```

Pass a `Queue.retry_policy` value and a `StepHandler`. Write database effects
through the connection passed to `perform`. A successful return saves its
string output in the same transaction. A handler error rolls back its writes
to a savepoint and records the failed attempt. Storage errors abort the
transaction. Inspect the recorded count and decision with
`store.inspect_step(run, "reserve")`.

For generated model writes inside `perform`, pass
`TransactionSession(connection)` to `create_in` or `update_in`. For a
custom query, use [`connection.sql[Row]`](sql.md#run-typed-sql-on-a-borrowed-connection).
The [receipt example](../tests/Workflows.terls) reads the mapper's uncommitted
insert with a locking template and reads the template's update through
the mapper. Both operations roll back together on a retry.

Workflows and queue jobs use `PostgresSessions.savepoint(connection, body, keep)`.
The callback runs on the same connection. When `keep` returns false, the
caller gets the callback's value after Turlo rolls back its writes.
An error from the callback or the savepoint commands propagates to the
owner. This lets a worker discard a handler's effects and still record a
retry under the original lock.

| Decision | Worker action |
| --- | --- |
| `StepPending` | Start the reserved operation. |
| `StepDone(output)` | Use the saved result. Replays skip the handler. |
| `StepRetry(at_ms)` | Call the same step again at or after the database timestamp. Earlier calls return the same deadline. |
| `StepFailed` | The retry limit was reached. Inspect and cancel the run. |

`store.parallel_steps` reserves the group and runs it through a bounded
`Tasks.parallel` scope. Supply an actor-local ledger factory and a handler
that captures only owned data. Results follow input order. Each operation
commits independently. After interruption, rerun the same group to recover
successful outputs and resume unfinished operations. Use a transactional
outbox or a stable key for effects outside PostgreSQL.

`make test-journal-db` generates an application, stops a worker during an
open transaction and starts a new VM against the same database.

### Persisting transitions

In [Workflows](../src/turlo/workflows/Workflows.terl), `run.advance(event, now_ms, program, store)`
accepts a `Definition` and a `Journal`. Keep `resume` free of side effects.
Two workers can compute the same next state. The journal must admit only
one writer at a given revision. On conflict, inspect the latest revision
before deciding whether to retry.

The [PostgreSQL journal](../examples/tasks/db/migrations/20261213000002_approval_journal.sql)
uses a unique run ID and revision pair. A single statement appends completion,
creates the task and writes the outbox event. An outbox error rolls back all
three changes, leaving the timer due. An external call outside that statement
would need an independent idempotency key.

The [crash test](../examples/tasks/scripts/VerifyCrash.terls) commits a receipt
in a second database, then fails the worker before it can record completion.
A new worker sends the same logical step key, `approval:45:2:notify`, and
finishes the run. The receiving database counts both deliveries and uses
a unique constraint to keep one receipt. Choose a stable key per logical
effect and keep it across retries. A receiver without deduplication may
perform the effect twice.

### Deploying new versions

Apply the additive migration before deploying version-aware workers. Drain
older workers that do not filter versions before producing new messages.
Existing rows and producers that omit `message_version` use version 1. New
producers must specify their version explicitly. The current task worker
only claims version 1. Failed-job inspection includes the version and the
retry command only resets supported jobs.

Keep the definition version fixed for the life of a run. Incompatible
changes require a new version. Retain the previous definition and worker
until its runs and messages have drained, or migrate them explicitly.
Unknown workflow versions remain inspectable. The current timer worker skips
them and the application rejects signals or cancellation under mismatched code.

Run `make test-workflows` for state transitions and `make test-workflows-db`
for the CLI, persistence, rollback and version checks in disposable PostgreSQL.

---

Previous · [Task scheduling](scheduling.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Broadcasting](broadcasting.md)
