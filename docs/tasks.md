[Documentation](REFERENCE.md) / Testing and operations

# Creating a task

## Create a task

`POST /projects/:project/tasks` accepts the same bearer credential and title as the draft route. A successful commit returns HTTP 201 with the database-generated ID, project, and trimmed title, for example `{"id":1,"project":"alpha","title":"first task"}`.

The application inserts the task and one `task.created` outbox entry through the same transaction connection. A failed outbox insert rolls back the task. Missing database configuration and database errors map to HTTP 503 with `{"error":"storage_unavailable"}`. If the connection fails during commit, the outcome can be unknown. Each POST represents a new task and the handler makes one write attempt. [Transaction](../examples/tasks/src/tasks/Store.terl) · [Schema](../examples/tasks/db/migrations/20261211000000_create_tasks.sql)

For local development, build the compiler and VM with libpq support from the main compiler checkout. This requires the PostgreSQL development library and `pkg-config`.

The tasks app pins `terlan-postgres` in its manifest and lock file. `make build` and `make check` fetch that revision, using the [release mirror](../distribution/README.md) to seed a clean cache. `make test-db` verifies task and outbox commit and rollback, migration replay, and bound reads through this package against a disposable PostgreSQL container.

```sh
(cd ../terlan && cargo build --locked -p terlan --features postgres-libpq --bin terlc --bin terlan-vm --bin terlan-native-worker)
```

[VerifyReads.terls](../examples/tasks/scripts/VerifyReads.terls) checks the results
of the HTTP transactions through two paths. The pinned driver counts rows using
positional parameters. Typed SQL templates bind Terlan strings and integers,
decode an optional task by title, and return an ordered list scoped to a
project. Both paths check that the failed write left no task behind.
The typed reads run after the transaction has finished on a separate connection.

---

Previous · [Task traces](traces.md) &nbsp; | &nbsp; [Contents](REFERENCE.md)
