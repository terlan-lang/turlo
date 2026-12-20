[Documentation](REFERENCE.md) / Application architecture

# Running an API

## Run and deploy an API

Use the [installed CLI](installation.md#compiled-commands) from the generated
`inventory-api` directory. It uses `TERLC` when supplied and otherwise
looks for `terlc` on your PATH.

```sh
turlo check
turlo build
turlo route list
_build/bin/inventory-api serve --host 127.0.0.1 --port 8080 --shutdown-grace-ms 5000
```

`turlo route list` reads the executable path from
`_build/terlan-package-build.json` and runs the application's `route:list`
command. Rebuild and restart after changing source. In another
terminal run `curl -fsS http://127.0.0.1:8080/health`. The starter returns
`{"status":"ok"}`. This checks liveness. Applications that require storage
before accepting traffic should add a separate readiness check with a
bounded database operation.

For deployment, run `turlo build` on a compatible build host with the
locked dependencies available. Deploy the application executable from
`_build/bin` and its required native libraries. Supply configuration through
the process environment. For applications with migrations, run
[`turlo migrate`](migrations.md#run-migrations) once from the release project before
routing traffic to the new version. Run the executable directly under
your process supervisor. For example, behind a local reverse proxy use
`_build/bin/inventory-api --host 127.0.0.1 --port 8080`. Verify health before
switching traffic, then remove the old instance from service.

### Graceful shutdown

On Unix, send SIGTERM or SIGINT to the foreground server. It closes the
listener and asks Hyper to drain HTTP/1 connections and HTTP/2 streams.
Requests in progress can finish. Long-lived SSE and WebSocket connections
can keep the server open until the grace period expires. Set
`--shutdown-grace-ms`, `TERLAN_SERVE_SHUTDOWN_GRACE_MS` or
`[serve].shutdown_grace_ms` in order of precedence. The default is 10 seconds.
A second termination signal or expiry cancels remaining protocol work. Allow extra
time in the supervisor for owner cleanup and any blocking native call
that cannot be interrupted mid-poll. Clients that lose a write response
should reconcile its outcome before retrying.

Run `make test-serve` for the generated PostgreSQL application and
`make test-shutdown` for [the live signal checks](../tests/Shutdown.terls).

### Inspect HTTP pressure

On Unix, wait for the startup URL from a packaged application built with
this runtime. Send `kill -USR1 "$pid"` to that running application process.
Confirm that the PID belongs to the packaged executable itself.
Older builds may terminate on this signal. The foreground server writes
one `terlc serve: pressure ` line followed by JSON to standard error. It
continues serving or draining. Closely spaced signals can coalesce.

| Field | Meaning |
| --- | --- |
| `protocol.reserved`, `capacity` | Approximate occupied and total VM protocol slots, including connections in transit and owner-local tasks |
| `protocol.fullSchedulers` | Number of schedulers observed at their slot limit |
| `routers` | Admission snapshots by loaded module. An empty object means no loaded gate. A null value means the cache was unavailable during sampling |
| `active`, `waiting` | Requests holding a permit and requests still waiting for one |
| `activeLimit`, `waitingLimit` | Maximum active and waiting requests for this policy |
| `peakActive`, `peakWaiting` | Highest observed occupancy since this router generation started |
| `admitted`, `rejected` | Permits granted and overload decisions that returned 503 |
| `queued`, `abandoned` | Requests that entered the queue and those that left before admission, including deadline expiry or cancellation |

A queued request can later count as admitted. An application-generated 503
does not increment `rejected`. Router totals reset on generation replacement.
Each gate is sampled under its own lock. Protocol counts and separate routers
can reflect slightly different instants. The host also samples at termination
and includes the latest snapshot in its shutdown metrics artifact.
Set `TERLAN_SERVE_RUNTIME_STATE_ROOT` to an absolute, writable directory
dedicated to this server to retain `artifacts/vm-runtime-observability-metrics.json`
after a packaged executable exits.

---

Previous · [Optional services](services.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Routing and signed URLs](routing.md)
