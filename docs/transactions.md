[Documentation](REFERENCE.md) / Relationships and writes

# Transactions and events

## Lock rows in a transaction

Use the transaction callback's connection to lock a bounded selection.
For example, two workers can each take a different available product.

```terlan
import inventory.Product.
import inventory.Product.ProductLocks.
import turlo.orm.Locks.{ForUpdate, SkipLocked}.

let available = ProductLocks(connection, project, ForUpdate, SkipLocked)
    .filter(Product.field_quantity().greater_than(0))
    .order_by_quantity(descending = true);
available.first()
```

`first()` returns an optional record. `take(5)` locks up to five records.
`select(Product.column_code(), 5)` returns only their codes and locks the
same rows. Use a positive limit. There is no extra lookahead row. The key
breaks sort ties, and `order_by(ProductDescending)` reverses that tie-breaker.

The constructor requires a transaction `Connection`. Make any changes on
that same connection before returning from the transaction callback.
Commit and rollback both release the locks. A lock by itself does not
mark work complete.

| Choice in `turlo.orm.Locks` | Behavior |
| --- | --- |
| `ForUpdate` | Reserve rows for changes. Ordinary reads can still see the committed snapshot. |
| `ForShare` | Allow concurrent shared locks and prevent conflicting writes. |
| `Wait` (default) | Wait for competing row locks subject to the transaction timeout. |
| `SkipLocked` | Skip unavailable rows and continue in order. A fully locked selection can return empty. |
| `NoWait` | Fail immediately on a conflicting row lock. Propagate the database error so the transaction rolls back. |

Propagate the error out of the transaction so PostgreSQL rolls it back.
Then compare `reason.code` with `LockUnavailable` from
[`turlo.database.PostgresSessions`](../src/turlo/database/PostgresSessions.terl).
PostgreSQL reports the same code for a lock timeout and a conflicting
`NoWait` request. Handle both as an unavailable lock.

| SQLSTATE | Error atom |
| --- | --- |
| `55P03` | `LockUnavailable` |
| `23505` | `UniqueViolation` |
| `23502` | `NotNullViolation` |
| `23503` | `ForeignKeyViolation` |
| `23514` | `CheckViolation` |
| `23P01` | `ExclusionViolation` |
| `40001` | `SerializationFailure` |
| `40P01` | `DeadlockDetected` |

These atoms require a compiler and PostgreSQL worker with SQLSTATE support.
Other server codes fall back to the general database error. Keep a fallback
branch and use the message only for diagnostics.

Attach `.observing(events)` to see successful statements. [PostgreSQL
examples](../examples/inventory/scripts/VerifyLocks.terls) exercise competing
transactions, mapped projections and release on rollback.

## Deliver a result after commit

Use `storage.commit` when a listener must see the committed snapshot. Import
`AfterCommit`, `AfterCommitError` and `Commit` from `turlo.database.PostgresSessions`.
Implement `AfterCommit[Listener, WarehouseRecord]` once with a
`committed(record: WarehouseRecord): Result[Unit, Error]` receiver.

```terlan
storage.commit[WarehouseRecord](Database.connect_default, (connection) ->
    when { Ok(saved) <- Warehouse.create_in(storage.borrow(connection), project, input) }
    else { Err(reason) -> Err(reason) };
    Ok(Commit(saved).after_commit(audit).after_commit(cache)))
```

Only the transaction owner can make this call. Borrowed sessions return
`TransactionBound` before running the callback. A rollback or a failed COMMIT
discards all pending delivery. Success runs the listeners synchronously in
registration order. Use a new connection for any further queries.

If a listener fails, subsequent listeners are skipped and the owner receives
`Err(AfterCommitError {cause: reason})`. **The database has already committed.**
Handle the delivery failure separately. Repeating the write could duplicate
it. These in-memory listeners have no automatic retries. For guaranteed
recovery after process failure, write a durable outbox entry in the transaction.
See the [inventory consumer](../examples/inventory/scripts/VerifyCommit.terls).

## Retry a transaction before delivery

When the complete transaction body is safe to repeat, set `attempts` on
the owning session. Three attempts allow the initial transaction and at
most two retries.

```terlan
storage.commit[WarehouseRecord](Database.connect_default, (connection) ->
    when { Ok(saved) <- Warehouse.create_in(storage.borrow(connection), project, input) }
    else { Err(reason) -> Err(reason) };
    Ok(Commit(saved).after_commit(audit)), attempts = 3)
```

The default is one attempt. A nonpositive value returns
`InvalidCommitAttempts` before opening storage. Turlo starts a fresh
transaction on the same pool only for `SerializationFailure` or
`DeadlockDetected`, including failures reported at commit. Each attempt
uses the remaining request budget. Exhaustion returns the last error.

Read mutable state again inside the callback. Keep database writes on the
supplied connection and propagate their original errors. An email, file
write or remote call inside the body could happen more than once. Register
effects on the returned `Commit` or use a transactional outbox. Only the
successful attempt delivers listeners and events. An `AfterCommitError`
never restarts the transaction, even if its cause is a serialization error.

## Dispatch typed events

Build one [dispatcher](../src/turlo/events/Events.terl) per event type. A listener
implements `Listener[Target, Event]` with `handle(event)`. A queue adapter
implements `EventQueue[Store, Event]` with `enqueue(event)`. Both return
`Result[Unit, Error]`. The adapter chooses the destination and encoding.

```terlan
import turlo.events.Events.{Dispatcher, Listener, EventQueue}.

let events = Dispatcher[Opened]().listen(audit).queued(shipping);
let event = Opened(depot = saved.key.depot);
Ok(Commit(saved).emit(events, event))
```

Return that result from a `Session.commit` callback to defer the event.
The caller still receives the saved warehouse. Each `emit` takes its
place among the other pending callbacks. A rollback discards both the
audit and the queue handoff. For immediate delivery use
`events.dispatch(event)`, even inside a transaction. Immediate effects
can outlive a rollback.

Registrations run in order. Each builder returns a new dispatcher.
A repeated registration runs twice. The first error stops dispatch.
Successful enqueue means the queue accepted the event. The worker owns
execution and retries. Repeating dispatch starts from the beginning,
so use a stable event ID to deduplicate effects when replay is possible.
For durable delivery across a crash between commit and enqueue, persist
an outbox entry inside the transaction.

Run `make test-events` for a [generated application](../tests/Events.terls)
and `make test-events-db` for [PostgreSQL rollback, visibility and queue
handoff](../examples/inventory/scripts/VerifyCommit.terls). The test queue
stores each depot in a separate file.

## Select a named connection and observe queries

Import `turlo.database.PostgresSessions.{Connections, Session}`. Each application
chooses its configuration keys. Declaring or selecting a URL-backed session
opens no database connection.

```terlan
let databases = Connections(
    {"primary", Session(environment.get("TERLAN_DATABASE_URL"))},
    {"reports", Session(environment.get("TURLO_REPORTS_URL"))});
when { Ok(reports) <- databases.connection("reports") }
else { Err(error) -> Err(error) };
Product.find_in(reports, key)
```

Lookup is exact. An unknown or blank name returns `UnknownConnection`.
Duplicate entries return `AmbiguousConnection`. A configured name with a
missing URL returns `StorageUnconfigured` when the first query needs storage.
You can also register `PooledSession(pool)` within the actor that opened it.

To log query metadata, import `turlo.orm.QueryEvents.{ExecutedQuery, QueryListener}`
and attach an observer to the selected session.

```terlan
type QueryLog.

impl QueryListener for QueryLog {
    (log: QueryLog) executed(event: ExecutedQuery): Unit ->
        println(Json.encode(event).to_string())
}.
```

`Product.find_in(reports.listen(QueryLog), key)` reports the connection
name, dialect, placeholder SQL, parameter count and elapsed nanoseconds.
Listeners run synchronously in registration order after a successful
statement, including empty results. A statement may still be rolled back.
Failed SQL and transaction setup statements produce no events.
Generated statements bind caller values separately. For custom calls to
`events.one` or `events.rows`, keep sensitive values in the parameter list
because the SQL string is visible to listeners.

Inside a transaction use `reports.borrow(connection)` to preserve the
selected name and listeners. For a directly bound mapper, use
`Product.bind(connection, project).observing(reports.events)`. Related
loads inherit the same observers. The [two-database checks](../examples/inventory/scripts/VerifyConnections.terls)
exercise routing, shared transaction identity, ordered delivery and parameter redaction.

---

Previous · [Model lifecycle](listeners.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Caching and feature flags](cache.md)
