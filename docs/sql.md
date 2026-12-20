[Documentation](REFERENCE.md) / Database and models

# Typed SQL and schema verification

## Run typed SQL on a borrowed connection

Use the transaction callback's connection as the SQL receiver to read
uncommitted ORM writes or lock a row. The PostgreSQL verifier checks
the projection against the application's snapshot.

```terlan
struct Stock { warehouse: String, quantity: Int }.

stock(connection: Connection, project: String, code: String): Result[Option[Stock], Error] ->
    connection.sql[Stock] {
        SELECT warehouse, quantity FROM products
        WHERE project = ${project} AND code = ${code}
        LIMIT 1 FOR UPDATE
    }.
```

The callback owns commit and rollback. Its SQL writes share the active
savepoint. Keep the handle inside the callback and the calling actor.
The runtime rejects a released handle with `resource.stale_handle` and
one sent to another actor with `resource.owner`. These diagnostics stop
the actor. Open a separate pool inside each parallel task.

Use `pool.sql[Stock] { ... }` for an independent read without the lock.
Both receiver forms use the supplied database even when the environment
selects another one. Only interpolated values occupy parameter slots.
Standalone `sql[Stock] { ... }` opens a separate client using
`TERLAN_DATABASE_URL` or `DATABASE_URL`.

Run `make test-sql-sessions-db` for [pool and transaction checks](../examples/inventory/scripts/VerifySqlSessions.terls)
and `make test-journal-db` for [workflow savepoints](../tests/Workflows.terls).

## Write a custom SQL report

Use the generated query when a report must inherit filters or query
listeners. A custom report can use a typed SQL template on the same connection.
Pass the authorized project explicitly and keep alternative predicates
inside the scope. Interpolations bind values. Put column names and ordering
expressions in the template itself.

```terlan
pub struct StockTotal { warehouse: String, lines: Int, units: String }.

pub stock(project: String, minimum: Int, exceptional: String, threshold: Int): Result[List[StockTotal], Error] ->
    sql[StockTotal] {
        SELECT warehouse, count(*) AS lines, sum(quantity)::text AS units
        FROM products
        WHERE project = ${project} AND (quantity >= ${minimum} OR code = ${exceptional})
        GROUP BY warehouse
        HAVING sum(quantity) >= ${threshold}
        ORDER BY sum(quantity) DESC, warehouse
    }.
```

The [inventory report](../examples/inventory/src/inventory/Reports.terl)
returns an exact total as text. PostgreSQL compares the numeric sum for
both the threshold and ordering. The [database checks](../examples/inventory/scripts/VerifyReports.terls)
cover totals beyond signed 64-bit range and a product code containing an
apostrophe. Inventory's current Git dependency checks result names.
The local PostgreSQL verifier adds column checks inside report expressions
and type checks for these aggregates. Those checks require a provider
revision containing the updated Wasm module.

To reuse a result across queries, declare it once in a module such as
[`inventory.ReportRows`](../examples/inventory/src/inventory/ReportRows.terl).

```terlan
pub struct Entry[T] { code: String, value: T }.
```

Import `inventory.ReportRows` in the query module. Name the output columns
to match the public fields. The order can differ from the declaration.

```terlan
quantities(project: String): Result[List[ReportRows.Entry[Int]], Error] ->
    sql[ReportRows.Entry[Int]] {
        SELECT quantity AS value, code FROM products
        WHERE project = ${project} ORDER BY code
    }.
```

The [shared row example](../examples/inventory/scripts/VerifySharedRows.terls)
uses `ReportRows.Entry[Option[String]]` for descriptions. With a schema
snapshot the compiler checks the concrete type of `value`, including
nullability. A query outside the declaring module cannot fill private fields.

For a small result, use a tuple and destructure it directly. The tuple
positions follow the `SELECT` list. A named struct instead matches the
output names. Keep aliases distinct because the driver reads each
selected value by name.

```terlan
stock(project: String): Result[List[{String, Option[String], Int}], Error] ->
    sql[{String, Option[String], Int}] {
        SELECT code AS sku, product_description AS description, quantity AS available
        FROM products WHERE project = ${project} ORDER BY code
    }.
```

In the [tuple example](../examples/inventory/scripts/VerifyTupleRows.terls),
`{"a", Some(""), 5}` has an empty description and `{"b", None, 5}` has
SQL NULL. With `LIMIT 1`, the result wraps the entire tuple in another
`Option`. For example, `Ok(None)` means no row matched, while
`Ok(Some({None, "b"}))` means the row exists and its first field is null.

The [profile report](../examples/inventory/src/inventory/ProfileDocuments.terl)
reads a configurable array in a JSONB column. A bound key selects the
array. Cast a bound position to `integer` so PostgreSQL indexes the array.

```sql
SELECT settings ? ${key} AS present,
       jsonb_array_length(settings -> ${key}) AS size,
       settings -> ${key} -> ${position}::integer AS entry,
       settings -> ${key} -> ${position}::integer ->> 'label' AS label
FROM profiles WHERE project = ${project}
```

For a required `settings` column, the local verifier expects `present: Bool`,
`size: Option[Int]`, `entry: Option[Json]` and `label: Option[String]`.
An empty array has size `Some(0)`. A missing key yields `None` for the
size and entry. A JSON `null` at a valid position yields `Some(value)`
with `value.is_null()` true. Use `->` to keep that distinction and
`->>` when you only need text. This report expects the key to
contain an array when present. For mixed document shapes the mapper's
[path length](models.md#combine-json-filters) guards the array operation.

The [warehouse rollup](../examples/inventory/src/inventory/StockRollup.terl)
filters products by quantity, groups them by warehouse and filters the
groups by count. The second CTE names the count `lines`. The outer left
join keeps warehouses without a qualifying group, so the result declares
`lines: Option[Int]`. For example, `rollup("gamma", 6, 1)` returns
`None` for the main warehouse and `Some(1)` for the west warehouse in
the inventory fixture. The local verifier checks both thresholds and
the optional result through the CTEs and the subquery.

The [stock leaders report](../examples/inventory/src/inventory/StockLeaders.terl)
uses `LEFT JOIN LATERAL` to select one product per warehouse. It sorts by
quantity and then code, so ties have a predictable winner. The inner
`LIMIT 1` leaves the outer result as `List[Leader]`. In the fixture,
`leaders("gamma", 6)` returns both warehouses. The west warehouse has
product `d` with six units. The main warehouse has `None` for both
product and units.

The [backup network](../examples/inventory/src/inventory/BackupNetwork.terl)
follows product backup assignments from one warehouse to the next.
`reachable("network", "main")` returns east, main and west in code order.
The links form a cycle. The recursive `UNION` keeps each project and
warehouse pair once, so it stops when it returns to main. An isolated
warehouse returns itself. A missing starting code returns an empty list.

The [catalog reconciliation report](../examples/inventory/src/inventory/CatalogGaps.terl)
finds codes present in exactly one source. It scopes each source to a
project, takes their `UNION` and removes the `INTERSECT` result with
`EXCEPT`. The first query names its field `code`, so both the Terlan
record and the final `ORDER BY` use `code` even though the second query
calls its field `external_code`.

When a table function hides the names behind `SELECT *`, a local struct
can supply the names to decode at runtime. The [report checks](../examples/inventory/scripts/VerifyReports.terls)
read `label` and `rank` from `unnest` with ordinality into a struct that
declares `rank` first. SQL cells are matched by name before nullable values
are wrapped in `Option`. The database still has to return the requested
columns. Use explicit projections for compile-time name checks.

The [location report](../examples/inventory/src/inventory/StockLocations.terl)
joins the warehouse table twice. The primary warehouse is required.
The backup uses a left join, so its label and revision are optional.
The effective label uses `coalesce(b.display_name, w.display_name)` and
always has a value. Include the project key in both join conditions to
keep identical warehouse codes in different projects separate.

Put a minimum backup revision in the `ON` clause to keep a product whose
backup fails the threshold. Putting the same comparison in `WHERE`
would exclude that product. The local PostgreSQL verifier checks bound
values in both places and reports ambiguous column references.

The [catalog report](../examples/inventory/src/inventory/CatalogCoverage.terl)
compares stock with external labels, keeping codes found on either side.

```terlan
pub struct Coverage { code: String, units: Option[Int], label: Option[String] }.

pub coverage(project: String): Result[List[Coverage], Error] ->
    sql[Coverage] {
        SELECT code, p.quantity AS units, a.label
        FROM products p FULL JOIN catalog_aliases a USING (project, code)
        WHERE project = ${project} ORDER BY code
    }.
```

The merged `project` scopes both sides of the comparison. A filter on
`p.project` alone would drop catalog-only rows. The merged `code` is
required because both tables require it. Either qualified code can be
absent. Use an explicit `USING` list when the match should stay stable
as the schema evolves. The companion `NATURAL JOIN` also compares
`revision` and will pick up any new shared names.

In the same module, `placements("gamma")` pairs two warehouses with
three catalog codes. The query left joins each catalog entry to its
product, then pairs the result with each warehouse in the same project.
The six rows distinguish three values of `Placement.assigned`.

| Value | Meaning |
|---|---|
| `Some(true)` | The product belongs to this warehouse. |
| `Some(false)` | The product belongs to another warehouse. |
| `None` | The catalog entry has no matching product. |

## Verify the PostgreSQL package

Run `make test-postgres-db` from Turlo for a focused check of the locked
inventory adapter against disposable PostgreSQL 18. It applies the migrations,
checks the schema snapshot and exercises named connections, typed report
rows and optional lookups after commit, rollback and statement timeout.
It requires Docker and `terlan-migrations`. Run `make test-postgres-verifier`
to install a temporary Turlo CLI and generate a PostgreSQL application
offline. The test verifies the locked Git revision, driver registration,
verifier configuration and schema diagnostics using the schema fixture
from the resolved package. It runs without a sibling adapter checkout.

To exercise the working PostgreSQL package from Turlo, run these checks
with a compiler built from the current workspace. The live check requires
a PostgreSQL-enabled native worker. For a local Cargo build, enable
`postgres-libpq` and leave `serve-runtime-bin` off. The `validation-union`
feature includes `serve-runtime-bin` and disables this worker's driver.

```sh
make test-report-diagnostics POSTGRES_SOURCE=../terlan-postgres
make test-postgres-consumer-db POSTGRES_SOURCE=../terlan-postgres
make test-postgres-sessions-db POSTGRES_SOURCE=../terlan-postgres
make test-postgres-types-db POSTGRES_SOURCE=../terlan-postgres
```

The three database checks create isolated applications and disposable
PostgreSQL 18 databases. The [catalog type fixture](../tests/postgres-types/Reports.terl)
reads a nested text domain, a nullable integer domain and a custom cast
whose function can return NULL. It binds domain values in an update and
decodes the cast in `RETURNING`. A failed domain constraint leaves the
previous quantity intact. Removing the cast from PostgreSQL must invalidate
the snapshot even when the migrations and tables are unchanged. Restoring
the cast must validate the original snapshot. The [compiler checks](../tests/postgres-types/Diagnostics.terls)
also reject invalid read and write types and altered snapshot metadata.
All four checks use the package's existing
`sql-verifier-v1.wasm` and leave the application's lock file unchanged.
Use `POSTGRES_REF` in place of `POSTGRES_SOURCE` to check a published Git
revision. Omitting both selects the bundled revision, which predates the
new verifier checks.

`test-postgres-sessions-db` selects the package once for inventory and a
freshly generated orders application. It runs the [session checks](../examples/inventory/scripts/VerifySqlSessions.terls)
with both database URLs unset and again pointing to another database.
An independent connection observes only committed stock. Discarding a
tentative update or recovering from a statement error must preserve the
outer write. The VM must reject expired and foreign handles.
The same package must enforce nested locks and pass the [workflow ledger
checks](../tests/Workflows.terls) through worker interruption and recovery.
The bundled revision is expected to fail at the nested lock check.

[Nested locks](../examples/inventory/scripts/VerifyNestedLocks.terls) exercise
a locking CTE, a write with a locking subquery and a pool read with
`FOR SHARE` inside `EXISTS`. The local verifier requires a transaction for
all three. The bundled verifier misses nested locks. Use a connection
for any locking statement. Division by zero returns `query_failed`.

The [diagnostic suite](../tests/ReportDiagnostics.terls) requires 48 successful
compilations and 175 expected rejections. For each rejection it checks that
the expected explanation and the opening line and column of a SQL template
in `Reports.terl` occur in the same compiler error. Use the local package
command above to exercise the updated verifier.

The aggregate cases include four valid and eleven invalid reports against
the schema snapshot, covering distinct counts and the result types of
minimum and maximum values. Three valid and eight invalid single-table
writes cover assignment targets, column references,
predicates, aliases and nullable result types in `RETURNING`.
The [WITH write check](../examples/inventory/scripts/VerifyCteWrites.terls)
inserts a product, updates its quantity and deletes it. The insert and
delete return `Result[Int, Error]`. The update uses `RETURNING` and yields
`Result[List[Stock], Error]` even though the lookup inside the CTE uses
`LIMIT 1`. The diagnostic suite also checks invalid columns on each write
and an incompatible field type. Run `terlc run scripts/VerifyCteWrites.terls`
from the inventory application against a disposable database seeded with
`tests/fixture.sql` using the updated local adapter and compiler.
Three valid conditional projections and seven invalid variants exercise
`COALESCE` and `CASE` in reads, grouped aggregates and `RETURNING`.
For example, `COALESCE(product_description, code) AS label` yields a
`String` because the product code is required. A quantity selected by
`CASE WHEN quantity > 0 THEN quantity END AS units` yields `Option[Int]`.
The [availability report](../examples/inventory/src/inventory/Availability.terl)
uses application values for the fallback, visibility flag and replacement
quantity. Its read and a corresponding `RETURNING` projection add two
valid and six invalid cases. The local adapter checks each parameter
against the other branches and compares both output fields with the
declared result type.
The [stock label report](../examples/inventory/src/inventory/StockLabels.terl)
projects `LOWER(BTRIM(COALESCE(product_description, ${fallback})))` and
its character count. The required fallback makes the label a `String`
and its length an `Int`. The [live comparison](../examples/inventory/scripts/VerifyScopedReports.terls)
checks the same [scoped mapper expression](expressions.md#normalize-text-in-a-scoped-query)
with an accented fallback containing an apostrophe. Two valid and seven
invalid scenarios check the report, bound values and nullable `RETURNING` fields.
The [stock margin report](../examples/inventory/src/inventory/StockMargin.terl)
calculates `(quantity - ${reserved}) * ${per_case}` and filters by the
remaining case count. The local verifier checks the operands, threshold
and output types in two valid and six invalid arithmetic queries.
The [database test](../examples/inventory/scripts/VerifyScopedReports.terls)
compares the report with the ORM calculation and exercises bigint overflow.
The [stock flags report](../examples/inventory/src/inventory/StockFlags.terl)
keeps every product and uses `IS TRUE` to match the ORM's `select_match()`
behavior. A missing description yields `false` even for a wildcard pattern.
Without that truth test the pattern comparison can return SQL null and
the field needs `Option[Bool]`. Three valid queries and eight invalid
variants cover the read and `RETURNING` result types and parameter checks.
The [typed upsert check](../examples/inventory/scripts/VerifyConflict.terls)
checks three valid conflict scenarios and eleven invalid variants. It
exercises the named primary key, both orders of the composite key and
targetless `DO NOTHING`. The local verifier rejects a missing constraint,
a check constraint, an incomplete key and a targetless `DO UPDATE`.
An incoming value uses `EXCLUDED.quantity` in the update. The stored row uses
`stored.quantity` in the update and the returned projection. A duplicate
with `DO NOTHING` or a failed revision guard yields an empty list.

The local adapter also checks three valid and five invalid binding cases.
For an integer column, bind an `Int` directly with `SET quantity = ${units}`.
For an intentional conversion from text, use `SET quantity = ${units}::bigint`.
The verifier checks each row of a batch against the column list. A type
mismatch identifies the parameter position and destination column.

For filters, two valid scenarios and seven invalid variants exercise the
same typed SQL used by the inventory example. The local adapter checks
bound ranges, list members, null-safe comparisons and revision guards.
For example, `${version} <= p.revision` expects an `Int` even with the
parameter on the left. A mismatched project identifier in an update or
delete fails during `terlc check`.

The locked revision still accepts an incorrect
count type, so this check currently fails with that revision. It needs no
running database.
Use `POSTGRES_REF=refs/heads/main` or a published tag to test GitHub directly.
Use `POSTGRES_SOURCE=../terlan-postgres` to test the local driver and Wasm
module together. Each run uses a disposable application and package cache.

Run `make test-postgres-db` to execute the inventory writes on PostgreSQL.
[VerifyReturning](../examples/inventory/scripts/VerifyReturning.terls) checks
the default quantity, a scoped warehouse change and optional fields on reads
and writes. For `Result[Option[Saved], Error]`, `Ok(None)` means the query
found no row. A matching row can have `backup == None` or a stored warehouse
such as `Some("main")`. For `min(quantity)`, a stored zero gives `Some(0)`
and an empty input gives `None`. These cases require the Terlan VM update
for optional SQL fields.

---

Previous · [Database records and pagination](records.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Scoped queries and filtering](queries.md)
