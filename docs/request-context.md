[Documentation](REFERENCE.md) / HTTP and security

# Request identity and channels

## Read request identity

HTTP handlers and source-owned SSE/WebSocket admission filters can read
`request.context()`, which returns an
`Option[std.service.Context.RequestContext]`. The host supplies a process-local
request ID, route and handler identity, release identity, source location, and
validated trace metadata. The snapshot travels with the request value through
native actor execution. Application services remain explicit handler dependencies.

Channel admission receives the same metadata and trace validation as ordinary
HTTP dispatch, including after an admission filter suspends. The middleware
example uses a `ContextInspection` request filter to return that snapshot before
opening `/channel/events` or upgrading `/channel/socket`. `make test-middleware`
checks these admission responses alongside the ordinary HTTP context endpoint.
This does not add context arguments to channel lifecycle callbacks.

`Request()` has no host identity. Direct tests can supply a snapshot with
`Request().with_context(identity)`; creating another request does not inherit it.
Ordinary request headers cannot choose the host request ID. The host validates
`traceparent`, and invalid values produce no trace context. This value contains
identity metadata, not an authenticated user or a live cancellation token.

`std.service.Context.current()` reads the current VM actor's request metadata,
including its actor ID. It works in HTTP handlers, SSE/WebSocket admission
filters and accepted channel callbacks, and remains stable across suspension. Nested VM children inherit the
request, trace and deadline snapshot with their own actor ID. Code outside a
host request scope receives `None`; constructing an in-memory request does not
install ambient state. Domain services remain explicit dependencies.

Accepted channel callbacks retain the admission request's identity and deadline
snapshot with their own actor ID. The admission deadline can expire while the
accepted stream or socket remains active; it is not a channel cancellation signal.
`Context.cancelled()` reads the calling actor's live host lifetime. It returns
false outside host work and while an accepted channel remains active, and true
inside terminal cleanup, including graceful close or drain. Cleanup can execute
while observing that ended lifetime; ordinary cancelled work remains stopped by
the VM. The query accepts no request identity and cannot inspect another request.
Explicit detached work is available through
`Process.entry[T](tag).spawn_detached()` (or `Process.spawn_detached[T](entry)`).
It clears request metadata and survives request completion or cancellation while
remaining owned by the VM generation. Served detached I/O and timers use the
existing protocol scheduler; a live regression verifies completion after HTTP 202.
Detached work also progresses after an abnormal parent exit. Mailbox waits after
I/O retain the actor's capability resources and consume both queued and later
messages. Actors beginning with a mailbox wait also retain their generation;
replacement leaves old work on its original code until completion, and owner
shutdown releases remaining waits. Both request-owned and detached children, and
asynchronous callbacks, return control to the protocol scheduler at yield boundaries.
Request-owned children retain request identity and cancellation; ending the request
also releases child tasks waiting on long timers. An unlinked child's failure leaves the parent's
request lifetime active. Compiled checks verify peer progress alongside 2,048 child
yields and the child's completion message. Tail-recursive native computation also
shares scheduler time through compiler-inserted reduction yields: checks require
eight computation resumes before the peer sends a message. A live HTTP check
interrupts a billion-step calculation with HTTP 504 and then serves a healthy
request. This evidence does not establish preemption of arbitrary native or FFI
calls that never reach a continuation boundary. This is not durable job delivery. Callbacks can also
retain their explicit request snapshot through the endpoint factories below. The current connection ID is a host
correlation token, not a stable identifier for a reused network connection.
Cancelling a parked request invocation also releases its nested actors,
including descendants whose intermediate parent has already exited. This
invocation cleanup preserves isolation between requests with identical metadata.
Live HTTP/1 TLS checks also verify that a client disconnect promptly releases
the unfinished handler and request-owned child tasks, while detached work survives
until server shutdown. A subsequent request succeeds. HTTP/2 checks reset two
concurrent requests independently: each releases its own handler and child,
preserves detached work, and leaves the shared connection serving new requests.
Completing an HTTP response also ends child work left by its request middleware,
handler, response middleware and error recovery. Abandoning the request ends those
scopes together, including callbacks that already returned. Channel admission has
the same cleanup boundary; accepted channels retain their own separate lifetime.
Cancellation and abandoned request waits notify existing execution owners, so
an idle child left behind by a migrated parent is released without another
message or timer wake. Protocol cleanup notifications remain pending even when
the control queue is full. Work cancelled while moving between owners is released
on arrival, even when the destination's cleanup sweep has already run; it does
not resume or retain a scheduler reservation.

Child actors started by accepted channel callbacks share the channel's work
lifetime. SSE drain/cancellation and WebSocket close/cancellation stop earlier
callback work before running terminal cleanup. Child work started during that
cleanup ends when the terminal callback finishes, fails or is abandoned. Await
cleanup work inside the terminal callback if it must finish before closure.
Closing one channel leaves other channels' child work intact.
[Served checks](../examples/middleware/scripts/CheckContext.terls)

The host enforces `request_timeout_ms` from `[serve]` configuration, the
`TERLAN_SERVE_REQUEST_TIMEOUT_MS` environment variable, or
`--request-timeout-ms` (default: 30,000 milliseconds). One budget starts after
request headers are parsed and covers body ingestion, handler execution, and
SSE/WebSocket admission. Expiration returns 408 while reading a body or 504
while executing the request. Parked work and temporary uploads are released;
a channel that loses the deadline race is cancelled before transport handoff.
Accepted streaming bodies have a separate lifetime.

The root router can bound work across requests. For example,
`routes.overload(Atom["reject"], 8)` admits eight requests and responds
with HTTP 503 to additional requests. With `Atom["queue"]` up to eight
more can wait in arrival order before the server starts returning 503.
Waiting consumes the original request deadline and expiry returns 504.
The server acquires a slot before reading the body and releases it on
completion, cancellation or stream handoff. This limit does not bound
the number of established streams. Source servers reject `spill` at startup
because there is no configured overflow destination.

The middleware example uses one slot when `TURLO_OVERLOAD` is set to
`reject` or `queue`. Run `make test-overload` to exercise both policies
with [simultaneous clients](../examples/middleware/scripts/CheckOverload.terls).

The timer is checked between executor polls: blocking code cannot be interrupted
mid-poll, and a response finishing after expiration is discarded before handoff.
`Request.context()` exposes `deadline: Option[Deadline]`. Its receiver methods
`remaining_ns()` and `expired()` use the host's monotonic clock; remaining time
is clamped to zero after expiration. The absolute deadline stays unchanged
across handler suspension and is also available to SSE/WebSocket admission
filters. Test-created contexts default to `None`. This is a deadline snapshot,
not a live cancellation token.
`make test-middleware-deadline` exercises the packaged app with a 150 ms
limit and verifies recovery after body, suspended-handler and tail-recursive
native-computation timeouts.

## Resource ownership and cleanup

| Resource | Owner | When to release it |
| --- | --- | --- |
| HTTP transport | The server | Return a response. The host manages connection reuse and closes streams independently on HTTP/2. |
| Binary upload | The request | Read `request.body_file_path()` during the handler. An empty path means there is no file. The server removes temporary files after dispatch, cancellation or failure. Copy data to application storage before handing a durable reference to a job. |
| SSE body or WebSocket | The accepted channel | Finish channel work on drain, close or cancellation. Await required cleanup inside the terminal callback. [Broadcast](broadcasting.md#broadcast-live-updates) membership ends with the subscription. |
| PostgreSQL pool and rows | The creating actor | Extract typed values before returning. Actor exit releases the worker resources. A transaction connection expires on the commit or rollback attempt. See [database deadlines](migrations.md#database-deadlines). |
| Native handles | The owning actor or host operation | Follow the package's release contract. Complete explicit finalization while the owner is alive. Send plain values or durable identifiers to another actor. |
| Packaged test server | The test process | Each served Make target using `server_fixture` waits for the server to exit and removes its private temporary directory, including extracted workers. |

Detached work can outlive a response. Give it its own resources and a
shutdown policy. A copied upload path or connection identifier does not
extend the original owner's lifetime.

## Channel handlers

Channel handlers can build an endpoint for each admitted request.

```terlan
Router()
    .sse_with("/feed/:topic", Feed(label = "updates"))
    .websocket_with("/socket/:topic", Socket(label = "messages"))
```

`Feed` implements `std.http.Sse.Handler`; `Socket` implements
`std.http.WebSocket.Handler`. Each trait has an `endpoint(request: Request)`
receiver method returning its channel's `Endpoint`. The
[example handlers](../examples/middleware/src/middleware/Channels.terl) capture
the request and their explicit application dependencies in ordinary callback
closures. Each connection gets its own request identity and route captures.
Those values remain available after callbacks suspend.

The middleware example configures `Sse.endpoint(max_pending_events = 1,
max_event_bytes = 65_536)` and `WebSocket.endpoint(max_pending_frames = 2,
max_frame_bytes = 65_536)`. The SSE producer supplies one event on demand.
WebSocket pairing uses a bounded outbound queue for each participant.
These limits apply to the channel. The codec, TLS and operating system can
also buffer data, so a client that stops reading may still receive several
events when it resumes.

Factories run after request filters and may suspend within the admission
timeout. Route discovery records them without calling them; endpoint policy and
callbacks are validated when the factory returns. Denial or timeout prevents
the channel from opening. Once accepted, the stream or socket has its own
lifetime: the captured context's deadline describes HTTP admission and may
expire while the channel continues. Cancellation callbacks can capture the
same context; they retain their existing synchronous execution contract.
Nested actors inherit context and the host work lifetime. Detached-work support
remains open. `make test-middleware` includes a served SSE context and
connection-isolation check in [CheckChannels.terls](../examples/middleware/scripts/CheckChannels.terls).

---

Previous · [Responses and OpenAPI](responses.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Browser authentication](authentication.md)
