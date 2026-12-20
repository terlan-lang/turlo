[Documentation](REFERENCE.md) / Background work

# Broadcasting

## Broadcast live updates

Use [Topic](../src/turlo/events/Broadcast.terl) for server-local delivery across WebSocket
and SSE connections. Choose a stable, server-controlled name for each tenant
and protocol version. Routes on the same server sharing the name share the
same publications, even if they have different URL prefixes.

```terlan
let updates = Topic(name = "project.alpha.v1", capacity = 32, pending = 4, max_bytes = 4096);
updates.mount(router, "/updates/alpha", guard, ProjectUpdates(project = "alpha"))
```

The [example](../examples/middleware/src/middleware/Updates.terl) configures a
bearer credential through `TURLO_UPDATES_TOKEN_SHA256`. It grants both read
and publish access. Supply a `RequestFilter` that checks the requested path
when those rights differ. Every new connection passes the filter, including
reconnections. The server does not recheck credentials on each frame.

- `/updates/alpha/socket` accepts text frames. The protocol turns valid input
  into a typed value, then encodes a fresh public payload. Returning `None`
  from the decoder suppresses a publication. The sender receives a copy.
- `/updates/alpha/events` receives the same data as SSE. Use a client that
  supports the required authentication headers. Native browser WebSocket
  and EventSource constructors cannot attach arbitrary bearer headers.
- Capacity counts both transports. A full topic returns 503. Each member
  has its own pending limit. A slow member loses its subscription when that
  queue fills. Budget for SSE framing as well as payload bytes.

Membership ends with the socket or response body. The last departure removes
the topic. There is no replay or cross-server replication. On reconnect,
subscribe first, fetch an authoritative snapshot, and reconcile newer updates
using application revisions when ordering matters. The example uses messages
as refresh notifications. Its version field identifies the protocol.

Run `make test-broadcast` with Node 24 for the [live transport check](../tests/Broadcast.mts).

### Relay committed events to private channels

Use [PostgresBroadcast](../src/turlo/events/PostgresBroadcast.terl) when each server
needs an independent copy of committed events. Generate the tables once.

```sh
turlo migrate generate broadcast vendor/turlo/scripts/Broadcast.terls
turlo migrate
```

Choose a stable, server-owned topic for each audience. Configure identical
limits on every server. The [orders application](../tests/live/Live.terl) keeps
two frames to demonstrate retention. Choose a larger history for longer
disconnects. Bind independent reader and service credentials to the topic.

```terlan
import turlo.events.PostgresBroadcast.Feed.

when { Ok(source) <- Feed(topic(), 2) } else { _ -> Router() };
source.authorize(readers, writers).mount(router, "/orders",
    (request: Request) -> source.catch_up(request, Database.connect_default(url))).
```

The reader filter runs on every WebSocket or SSE admission and every replay
request. Subscriber frames are ignored. Only the service filter admits
`/orders/publish`. A publisher can submit arbitrary frames to this topic.
Keep its token in a trusted worker and use distinct topic names for unrelated
audiences, including any other routes on this server.

Select the public fields once in the transaction that changes the order.

```terlan
let queue = source.events[Shipped](connection, (event: Shipped) -> Json.encode({code: event.code}));
Dispatcher[Shipped]().queued(queue).dispatch(event).
```

Propagate dispatch errors so PostgreSQL rolls back the change. For a single
public value use `source.publish_in(connection, value)`. A per-topic counter
orders commits. Aborting the transaction restores its revision and history.
Keep the transaction short and acquire multiple topics in a consistent order.

Run one relay per server and topic. Pass a [queue worker](../src/turlo/queue/Queue.terl)
and a shared time budget to bound retries. This example drains up to 100
frames and stops at the first idle poll.

```terlan
let sink = SocketSink(url = address, token = token);
let relay = Relay(source = source, pool = pool, instance = "east", sink = sink);
worker.work(relay, budget, 100, (stats) -> stats.processed >= 100 or stats.idle > 0).
```

Use `source.head(pool)` to read the latest committed revision. An unpublished
topic returns `Ok(0)`. Database errors propagate to the caller. A fresh live
view uses this revision to skip earlier notices. To resume an existing view,
use its last delivered revision instead.

For one attempt, call `source.relay(pool, "east", sink, budget)`.
Use a stable instance name and a direct address
such as `ws://127.0.0.1:8080/orders/publish`. The [Node 24 adapter](../scripts/Publish.mjs)
accepts cleartext on loopback only. It opens a WebSocket per frame, waits
for the server echo and exits. Each attempt uses one connection slot and
holds a relay cursor transaction until acknowledgement. Provision headroom
for the relay. If all slots are occupied, the cursor waits for a successful retry.
Back off on a transport error or an idle result. A worker crash can repeat
a revision. For transport-independent tests pass `ExpectedFrame(frame = expected)`.

On reconnect, subscribe first and buffer incoming frames. Fetch
`/orders/changes?since=41` using the last applied revision. Apply one frame
at a time until HTTP 204. Compare the decimal revision strings as integers,
discard duplicates and replay any gap. If the response or live frame contains
`reset: true`, reload an authoritative snapshot with its corresponding revision
before applying newer frames. Start a new subscriber the same way. Limit each
client buffer and reload on overflow. The relay acknowledgement confirms local
fan-out and carries no guarantee that a browser applied the update.

Run `make test-live-db` for the [transaction checks](../tests/live/Check.terls)
and [two-server transport test](../tests/live/Transport.mts).

---

Previous · [Durable workflows](workflows.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Application testing](testing.md)
