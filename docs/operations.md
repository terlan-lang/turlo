[Documentation](REFERENCE.md) / Application services

# Processes, HTTP clients and streams

## Run a bounded command

Pass a trusted `std.system.Process.Command` to [Runner](../src/turlo/runtime/Processes.terl).
Keep arguments separate from the executable. The same `Work.Budget` covers
every attempt and retry delay. Each launch uses the smaller of the
command timeout and the remaining budget.

```terlan
let command = Process.command("/bin/cat").with_stdin("hello");
Runner(command).run(budget)
```

The result preserves the standard `Output` and `ProcessError` types. Inspect
`output.status` even after a successful launch. The VM captures stdout and
stderr within the configured combined byte limit and returns them on completion.

For a replay-safe command, pass `Operation("invoice.render").listen(observer).retry(policy)`
as the second constructor argument. Obtain the policy from
`Queue.retry_policy(tries, delay_ms)`. Only a timeout or temporary failure
exit code 75 permits another attempt. A timeout can occur after side effects.
Use a constant label without secrets. [Observers](../src/turlo/runtime/Operations.terl)
receive the sampled origin, attempt number, timeout, duration, optional exit
status and budget expiry flag. A runner without a policy makes one attempt.

Use `runner.using(budget, ExpectedCommand(command = command, output = expected))`
in tests. An unexpected command fails locally. The [process checks](../tests/CheckProcesses.terls)
also show a custom executor that simulates transient failures.

## Call a configured HTTP service

Configure [HttpClient](../src/turlo/http/HttpClient.terl) with a trusted origin and
a constant operation name. Obtain the shared budget from `Work.within_ms`.
The client accepts origin-relative paths with an optional query string.

```terlan
when { Ok(client) <- HttpClient.client("https://orders.example", Operation("orders.create")) }
else { Err(reason) -> Err(reason) };
client.post("/orders", {item: "tea", quantity: 2}).send(budget)
```

Use `client.get("/orders/42").send(budget)` for reads. Use
`client.header(name, value)` to obtain a new client with a validated header.
An HTTP error status still gives you a `Reply`. Check `reply.successful()`,
inspect `reply.status`, then read the text body or decode `reply.json()`.

The optional third and fourth configuration arguments set the timeout in
milliseconds and maximum response bytes. Defaults are 30 seconds and 1 MiB.
The shared deadline caps each attempt. An explicit `Operation.retry(policy)`
allows GET retries for transport timeouts, temporary unavailability and HTTP
502, 503 and 504. POST runs once. Attach an [observer](../src/turlo/runtime/Operations.terl)
to the operation to trace timings and status without logging the URL, headers
or body.

`send` requires curl on the trusted host PATH and permission to run
`std.system.Process`. The adapter sends configuration over stdin, disables
curl startup files and proxies, and does not follow redirects. Use HTTPS
for credentials. The adapter buffers text and JSON within Terlan's process
limits. For another implementation, supply a `Transport` with
`call.using(budget, transport)`. The [local checks](../tests/CheckHttpClient.terls)
use `ExpectedRequest` and a transient failure fake without contacting an
external host. Run `make test-http-client` to exercise the live loopback server too.
Run `make test-operations-new` to check both child processes and HTTP calls
in a freshly generated application.

## Consume live output

Implement [Sink](../src/turlo/runtime/Streams.terl) on the application destination.
Its `accept_chunk(source, data)` receives a source name and a nonempty
`Bytes` value. Return `Ok(Unit)` to continue or `Err(reason)` to stop
and release the producer. The reader waits for each acknowledgement.
Keep the callback short and enforce the budget on any I/O inside it.

```terlan
Runner(command).stream(budget, 4096, sink)
client.get("/export").stream(budget, 4096, sink)
```

These calls require a Terlan VM with [process streaming](https://github.com/terlan-lang/terlan/blob/main/std/system/Process.terl)
on Linux or macOS and permission to start the command. The HTTP adapter
uses curl with output buffering disabled. Choose a chunk size between 1
and 65,536 bytes. The original combined command output bound or HTTP body
limit still applies. Chunks can split a UTF-8 character or application record.

Processes report `stdout` and `stderr` separately and return the exit code.
HTTP reports `body` and returns the HTTP status **after** the last chunk.
Stage changes until the final status is acceptable. A failed transfer may
have delivered a prefix. Streaming always makes one attempt, including when
the operation has a retry policy. A consumer failure is returned to the
caller. The same operation observer receives one terminal event.

Pass an injected [Source](../src/turlo/runtime/Streams.terl) to
`stream_from(budget, chunk_bytes, source, sink)` to test without launching
a command. Turlo calls `close_output()` on completion or failure. See
[CheckStreams](../tests/CheckStreams.terls) for a fake response and a child
that waits for the first chunk to be processed before producing more output.
Run `make test-streams` for the process, HTTP and live SSE cases.

---

Previous · [Mail and notifications](notifications.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Concurrency and supervision](concurrency.md)
