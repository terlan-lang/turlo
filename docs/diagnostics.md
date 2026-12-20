[Documentation](REFERENCE.md) / Testing and operations

# Request diagnostics

## Inspect a request and its jobs

New PostgreSQL applications include `trace:show` in the [console](../templates/api/Console.terls.in).
To enable the [journal](../src/turlo/observability/Diagnostics.terl), generate its table once.
Install the queue and scheduler migrations separately if your application uses them.

```sh
turlo migrate generate diagnostics vendor/turlo/scripts/Diagnostics.terls
turlo migrate
turlo command trace:show request-42
```

Create a `Journal(pool = pool)` in the current actor. Match
`Some(scope)` from `journal.request(request)` to capture the host request ID
and sampled upstream trace. A request without host identity returns `None`.
For a command or scheduler, use `journal.scope(id)` with a unique run ID.
Keep these IDs distinct across hosts sharing the journal. They are lookup
keys and provide no authorization.

| Operation | Application code |
| --- | --- |
| Record a fixed public checkpoint | `scope.info("orders.create")` |
| Time an HTTP handler | `scope.http(request, handler)` |
| Report server errors | `policy.report_to(scope)` |
| Time successful SQL statements | `QueryEvents().listen(scope)` |
| Record a schedule decision | `scope.schedule(runner, item, handler)` |
| Enqueue with the originating request ID | `scope.dispatch(destination, payload)` |
| Enqueue inside a business transaction | `scope.dispatch_in(connection, destination, payload)` |
| Record worker retries, failures and successes | `jobs.consumer(handler, retry).observe(journal)` |
| Export the latest 200 entries in identity order | `journal.inspect(id)` |

The [example](../tests/Diagnostics.terls) carries the request scope into a
scheduled enqueue. A failed worker rolls back its handler writes before
recording the retry or quarantine decision. The worker records the decision
and settles the job in one transaction. A journal write failure rolls both
back. Keep the enqueue entry until the job and any replays are finished.
Workers skip jobs without a journal entry. Use one database for the journal,
the destination and the worker. HTTP, error, schedule and query observers
are best effort. Give them a connection independent of any open transaction.

Restrict report access to operators. The JSON report contains `request_id`,
`events` and `truncated`. An unknown ID has an empty event list. Look for
`job.failed` and its `job_id` and attempt number, even after replay.
The journal excludes headers, bodies, SQL, bindings, payloads, output and
exception messages. Supply only public constants to `info`. Checkpoint labels
and correlation IDs are stored verbatim. Plan retention for this append-only
table. Run `make test-diagnostics-db` to exercise the PostgreSQL path.

---

Previous · [Factories and seeding](factories.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Task traces](traces.md)
