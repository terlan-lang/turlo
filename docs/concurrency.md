[Documentation](REFERENCE.md) / Background work

# Concurrency and supervision

## Map work across VM actors

Use [Tasks](../src/turlo/runtime/Tasks.terl) for independent work that must finish
before returning a result. Create a shared budget with `Work.within_ms`.
The active request deadline takes precedence if it expires sooner.

```terlan
import turlo.runtime.Tasks.
import turlo.runtime.Work.Budget.

load_all(ids: List[Int], budget: Budget): Result[List[String], Error] ->
    when { Ok(scope) <- Tasks.parallel(4) } else { Err(reason) -> Err(reason) };
    scope.map(ids, budget, (id: Int, remaining: Budget) -> load_name(id, remaining)).
```

The application supplies `load_name`. Turlo starts at most four callbacks
at a time in this example and returns names in input order. The limit
applies to one invocation. An empty input starts no actors.

Each callback receives a copy of its captures. Open actor-owned resources
such as database pools inside the callback. Pass the remaining budget to
blocking operations. Return an error for a failed lookup. The first error
received stops admission and requests cancellation of active siblings.
Cancellation cannot undo completed effects. A missing reply is bounded
by the deadline and returns `TaskExpired`.

The VM entry `spawn_27851` belongs to Turlo. The application supplies no
entry tags or mailbox code. Run `make test-parallel` for the
[generated application test](../tests/Tasks.terls).

### Continue work after a response

`Tasks.background(() -> refresh_index(id))` sends an owned callback to
a detached actor. The callback can start while the response is being
sent and continue after the request ends. Return `Unit` from the callback
and handle its errors there. Capture identifiers and other owned values.
The child retains deployment and actor identity. Its request and connection
IDs are empty, and it has no inherited deadline or trace. Create its deadline
inside the callback.

For work that depends on a successful transaction, start the callback
inside an [after-commit listener](transactions.md#dispatch-typed-events). Use a durable
queue when the operation must survive a restart. Run `make test-parallel-http`
to check the [live handler](../tests/background/src/background/Http.terl)
and its [client](../tests/background/scripts/Check.terls).

## Supervised workers and rooms

Use [Services](../src/turlo/foundation/Services.terl) from the VM actor that owns a worker.
The application selects a supervisor policy and supplies a typed child entry.
For example, the following worker receives integers through a public
`spawn_803()` entry in the application image.

```terlan
import std.core.{Result, Unit}.
import std.core.Result.{Err, Ok}.
import std.vm.Process.
import std.vm.Supervisor.{ChildSpec, OneForOne, Permanent, Supervisor, SupervisorError}.
import turlo.foundation.Services.

send_work(): Result[Unit, SupervisorError] ->
    let owner = Supervisor(809, OneForOne, 2, 100);
    let child = ChildSpec(1, Process.entry[Int](803), Permanent, 0, 0, 0, 2);
    when { Ok(service) <- Services.start(owner, child) } else { Err(error) -> Err(error) };
    service.send(42).
```

Keep the owner alive for the lifetime of the service. Each send resolves the
current child, so the handle follows replacements. A process returned by
`service.current()` identifies just one instance. Sends can fail during
backoff and after shutdown. A successful send gives no processing guarantee.
`service.stop()` requests shutdown and cancels pending restarts. The VM owns
timers, the restart budget and the shutdown deadline.

Use `service.restart_history()` to inspect the VM's retained restart
decisions for that child, including old and new process IDs, reason, outcome
and backoff. Read `Supervisor.snapshot(owner)` for the whole supervision tree
owned by that supervisor, including children awaiting restart. Both operations
return snapshots. Repeated reads can contain the same events.

Use `Services.start_persistent(owner, child, recovery)` to provide a separate
entry for restoring a local checkpoint and replaying events. The application
owns encoding and replay. This does not persist mailbox delivery.

Use `Work.within_ms(500)` to start a local budget. It returns
`Err(InvalidTimeout)` for a nonpositive or unrepresentable duration and
respects an earlier host deadline. For a `Service[Job[T]]`, call
`service.submit(value, budget)`. An expired submission returns
`Err(Expired)`. The worker calls `job.take()` to check again after mailbox
delay. Check `job.budget.active()` before further effects after a wait.
The budget uses the VM's monotonic clock. Keep it out of persisted messages
and construct a fresh budget when a durable worker starts. A job deadline
is cooperative and does not interrupt an arbitrary blocking call.

The [middleware example](../examples/middleware/src/middleware/Http.terl)
passes a job to a request-owned child and waits on the handler's mailbox.
`GET /calculate/fast` checks that the child sees the same host deadline.
`/calculate/short` lets the job expire before the child reads it.
With the 150 ms deadline used by `make test-middleware-deadline`,
`/calculate/slow` expires while the handler awaits a reply. The HTTP
deadline bounds the wait even if a child never replies.

Inside a room actor, keep the [Room](../src/turlo/events/Rooms.terl) returned by
`Rooms.open[Int](capacity)` as loop state. Keep the updated room from
`subscribe(peer)` or `unsubscribe(peer)` for the next command. Joining twice
is idempotent, including at capacity. A new member receives `Err(RoomFull)`
at the limit. `publish(value)` sends once to each registered process.
Membership is in memory. The application must remove disconnected subscribers
and rejoin after a restart. Capacity bounds membership only. A slow subscriber
can still accumulate messages.

Run `make test-services` for the [compiled examples](../tests/ServicesTest.terl).
The crash tests intentionally emit child failure diagnostics.

---

Previous · [Processes, HTTP clients and streams](operations.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Queues and workers](queues.md)
