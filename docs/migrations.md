[Documentation](REFERENCE.md) / Database and models

# Schema migrations

## Generate migrations from Terlan

Use [turlo.database.Schema](../src/turlo/database/Schema.terl) to describe PostgreSQL changes
without writing SQL. In a Terlan script, pass the table plans to
`Schema.emit` in dependency order.

```terlan
import turlo.database.Schema.

Schema.emit([
    Table("categories").model().text("label").unique(["project", "label"]),
    Table("items").model().text("category").text("title")
        .references(["project", "category"], "categories", ["project", "code"])
        .index("items_by_category", ["project", "category"])
]).
```

`Schema.model` supplies the two required text columns, composite primary
key and positive revision used by a scoped mapper. The default key is
`(project, code)`. For a database-assigned key use
`Table("events").identity().text("project").revision()`.
Use `exclusive` to require exactly one of several nullable targets.

The [catalog example](../examples/inventory/db/schema/CreateCatalog.terls)
and its [upgrade](../examples/inventory/db/schema/UpgradeCatalog.terls)
are independent of the inventory migration history. From the example
application, generate them in a separate directory.

```sh
../../bin/turlo migrate generate create_catalog db/schema/CreateCatalog.terls _build/catalog
../../bin/turlo migrate generate upgrade_catalog db/schema/UpgradeCatalog.terls _build/catalog
../../bin/turlo migrate plan _build/catalog
```

Omit the final directory to use `db/migrations` in your own application.
The CLI runs the supplied script locally. Use trusted scripts and reserve
stdout for the migration. The standalone tool names the SQL file and
validates the staged history before publication. Existing migration names
are refused. Review and commit the resulting forward SQL. Generation
does not connect to PostgreSQL. PostgreSQL checks referenced objects and
data constraints during application.

Use `Table("items", AlterTable).rename_column("title", "description")` to rename
a field without deleting its contents. Adding a required column to a
populated table needs a default or a staged backfill. For example,
`.integer("quantity", false, Some(0))` initializes existing rows to zero.
`drop_column` deletes stored values. Call `Schema.render` for a
`Result` containing the SQL or a validation error.

### Clear an entire table

For a disposable staging table, put the reset in an explicit forward
migration. The [import buffer example](../examples/inventory/db/schema/ClearImports.terls)
uses the following plan.

```terlan
import turlo.database.Schema.
import turlo.database.Schema.{Table, AlterTable}.

Schema.emit([Table("import_rows", AlterTable).truncate()]).
```

Generating the file leaves the database unchanged. Applying it removes
**every project's rows** and restarts the table's owned identity sequences.
PostgreSQL rejects the operation if another table references this one by
foreign key. A failed migration rolls back both rows and sequence changes.
Once the migration commits, applying the same history again skips the reset.

For a single project, use `query.delete_all()` on its scoped model query.
Only existing-table schema plans support `truncate()`.

## Inspect a schema snapshot

Run `turlo migrate inspect` to list public tables or
`turlo migrate inspect items` for a table's columns, constraints and indexes.
The command reads `db/schema.snapshot.json` offline. Pass `--snapshot FILE`
to inspect another snapshot. Use `turlo migrate snapshot --check` to verify
the snapshot against the database and migration history.

## Squash a PostgreSQL schema

After applying all migrations, export a baseline from a trusted database.
Keep it outside the migration directory. The command refuses to replace an
existing file. Keep the original migrations in version control for checksum
verification and upgrades of databases that have already applied them.

```sh
turlo migrate squash --output db/catalog-baseline.sql
```

The baseline contains the public schema and rows from
`terlan_schema_migrations`. It excludes application rows, ownership and
grants. Provision any required extensions, other schemas and permissions
separately. Run during a pause in schema changes. Turlo compares migration
history before and after capture. Out-of-band DDL is outside that check.

Treat the baseline as executable SQL. Review it before using it on a new
database with an empty public schema. Set `TERLAN_DATABASE_URL` to the
destination, then run

```sh
turlo migrate apply --baseline db/catalog-baseline.sql
```

The independent planner checks the recorded history against local files.
The restore takes the migration lock and runs in one transaction. The
normal adapter then applies any newer files in a separate transaction.
If that second step fails, correct the issue and run `turlo migrate` to
resume. Existing installations always use the ordinary migrate command.

Install PostgreSQL client tools compatible with the server. Capture uses
`pg_dump` and `psql`, and restoration uses `psql`. Baseline commands
accept PostgreSQL URLs with an optional `sslmode` query parameter.
For passwords requiring URL escaping, omit the password from the URL
and configure `.pgpass` or `PGPASSWORD`.

Run `make test-schema` for offline checks, `make test-schema-db` for a
fresh installation and populated upgrade, and `make test-schema-baseline-db`
for baseline capture and restore against disposable PostgreSQL instances.

## Run migrations

Generated application scripts import `postgres.Commands.run`; the selected
package owns command dispatch as well as database operations. To add the same
entry point to an existing project, pin and fetch the package, then run
`turlo migrate init --adapter postgres.Commands` from the project root.
The initializer preserves existing scripts. Non-web applications can run
`terlan-migrations init --adapter postgres.Commands` directly.

`turlo migrate snapshot` captures the current PostgreSQL catalog to
`db/schema.snapshot.json`. Use `--output FILE` for another destination or
`--check` to detect drift without changing the file. The pinned package captures
catalog metadata and history under the migration lock; the standalone tool
checks that migrations are applied and writes the version-one snapshot.
`terlc db snapshot` delegates to the same application script, including for
non-web projects. Live compiler database commands now require this script and
report setup instructions when it is missing; there is no built-in fallback.
`make test-db-snapshots` selects snapshot interoperability checks for the database
integration suite. The focused `tests/Migrations.terls -- --snapshot-live` mode
checks pending-migration rejection and matching Turlo/compiler snapshots.

From `examples/tasks`, run `../../bin/turlo migrate validate` to check the SQL files in `db/migrations` offline. Creation, validation, and planning use the standalone `terlan-migrations` tool. Run `make migration-tool` from the Turlo directory to check that it is available. Set `TERLAN_MIGRATIONS` to select an installed executable. Non-web applications can invoke the same tool directly. To add a migration, run `../../bin/turlo migrate new add_labels` and fill in the generated SQL template.

The planner assigns the current UTC second or the second after the latest
migration, whichever is later. This keeps `migrate new`, `migrate generate`
and `make resource` in order when they run in quick succession or the
project history is ahead of the local clock. The staged generators use
`flock` on the migration directory during publication.

`../../bin/turlo migrate plan [directory] [--history FILE|-]` emits a JSON plan containing ordered pending migrations, SQL, source line numbers, and checksums. The optional history input is a JSON array of applied migration rows. Use `--history -` to read it from standard input. Without history, all local migrations are considered pending. Invalid or conflicting history fails without emitting a plan. The command does not connect to a database or execute SQL. An executor must acquire its database lock and read current history before requesting a plan. See the [planner interface](https://github.com/terlan-lang/terlan/blob/main/crates/terlan-migrations/README.md).

With `TERLAN_DATABASE_URL` set to the target PostgreSQL database, these commands show its history before and after applying pending files.

```sh
../../bin/turlo migrate status
../../bin/turlo migrate
../../bin/turlo migrate status
```

Without a database URL, status lists local files as pending through the standalone tool. A repeated apply skips files already recorded in the database. Each migration command accepts an optional directory. Database status and apply run the application's `scripts/Migrate.terls`, which calls its pinned `postgres.Migrations` adapter. The adapter owns the transaction lock, history reads, SQL batches, and history writes. `TERLC` selects the script runner. New PostgreSQL applications include this script. [CLI](../bin/turlo) · [Migration checks](../tests/Migrations.terls)

For a disposable local database, `../../bin/turlo migrate rebuild --dev --confirm` drops and recreates the public schema and reapplies all migrations. `migrate reset` is an alias with the same required flags. The PostgreSQL package validates the target before connecting and rejects remote hosts, protected transport, and connection overrides. Reset and apply share one transaction, so failure restores the prior schema and data. See the [tasks lockfile](../examples/tasks/terlan.lock) for the exact driver revision.

The compiler's `terlc db migrate`, live `status`, `rebuild`, and `reset` commands also delegate to this application script. This convention works for non-web Terlan projects. A failed script does not trigger a fallback to the compiler's built-in executor. `make test-db-compiler-adapter` selects that command path for the database integration suite.

From the Turlo checkout, `make migrate` runs the same command for the example app. Configure the project and token digest as above, then run `make serve`. The database role needs schema creation privileges for migrations and write privileges for the application.

`make test` exercises the four POST routes, the GET listing, and the application clients with database configuration absent. `make test-db` starts a disposable PostgreSQL 18 container, runs the migration, creates a task through HTTP, and inspects the committed task and event. It then forces an outbox constraint failure and checks both row counts after rollback, followed by served pagination and project-isolation checks. The database test requires Docker and OpenSSL. [HTTP and database checks](../tests/Preview.terls)

## Database deadlines

The [shared PostgreSQL session module](../src/turlo/database/PostgresSessions.terl) reads
the current request deadline before each task query or mutation. It sets
PostgreSQL's transaction-local `statement_timeout` to the remaining time,
rounded up to a positive millisecond and capped by any stricter database
setting. Use `PostgresSessions.transaction` with an existing pool. It refreshes the
budget after a successful callback, before PostgreSQL starts a fresh timer
for `COMMIT`. An expired budget causes rollback. Budget checks cost one
extra query per statement and one before commit. A standalone read with
a deadline runs inside a transaction so the settings cannot leak into
later requests. Scripts without a host deadline keep the database defaults.

On servers that expose `client_connection_check_interval`, the adapter
also requests a disconnect check at most every 50 ms during long queries,
preserving a shorter configured interval. This checks the database socket.
The server must first release the request's connection, and the database
host must support socket closure detection. Keep the statement timeout as
a fallback. These transaction settings take effect after login.

`make test-db-deadline` uses a disposable PostgreSQL 18 database to delay
login, an outbox insert and a deferred constraint during commit. It checks
a 1.2 second HTTP deadline, a client disconnect, a tighter 150 ms database
timeout and a successful later write. A client timeout alone cannot tell
you whether a write already committed. Avoid retrying a write without an
idempotency guarantee.

---

Previous · [Resource generation](resources.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [PostgreSQL models](models.md)
