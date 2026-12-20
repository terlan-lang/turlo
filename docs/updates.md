[Documentation](REFERENCE.md) / Relationships and writes

# Updates and batch writes

## Create a record only when missing

For a caller-assigned key, pass a typed draft to the scoped mapper.
Both methods return the stored record and a `created` flag.

```terlan
products.find_or_create(NewProduct("bolt", "main").with_quantity(4))
```

`find_or_create` looks up the scoped key first. On a hit it leaves every
field and the revision unchanged. On a miss it inserts the supplied fields
and lets database defaults fill the rest. If a concurrent insert wins,
PostgreSQL skips only that key conflict and Turlo reads the winner in a
fresh statement. A concurrent deletion can yield `MissingRecord`. Other
constraint violations remain errors.

`products.update_or_create(draft)` uses the same lookup. On a hit it
updates the supplied non-key fields at the revision it observed. Omitting
a field preserves its stored value. A key-only draft leaves a hit unchanged.
A competing edit can return `RevisionConflict`. With at least one selected
and supplied non-key value, `upsert` handles both branches in one SQL statement.

Use `Product.find_or_create_with(storage, project, draft, listener)` for a
transactional creation callback. `Product.update_or_create_with` takes
separate creation and update listeners after the draft. Only the matching
callback runs. A rejection rolls back the write and callback database
changes. Borrowed sessions use a savepoint to keep earlier caller work.

Use the generated [creation pipeline](#prepare-new-records) to transform a
draft on a miss. For example, match a specification by its product key.

```terlan
let hooks = SpecificationCreation().prepare(rule).listen(audit);
let draft = NewSpecification("spec-1", "mug", "Stoneware");
hooks.find_or_create(storage, project, draft, SpecificationByProduct)
```

Preparation must preserve the selected key. Changing the product in this
example returns an error with code `SpecificationMatchChanged`. A direct
match skips both creation callbacks. With simultaneous misses both writers
can prepare, but only the winner retains database changes made on the
supplied connection and runs the creation listener. A savepoint rolls back
the losing attempt. Keep external effects outside preparation.

`hooks.update_or_create(storage, project, draft, SpecificationByProduct)`
uses the original draft for edits on a match, including a concurrent
winner. Use `hooks.update_or_create_with(storage, project, draft, edit,
SpecificationByProduct)` to observe those edits.

The [conditional write checks](../examples/inventory/scripts/VerifyConditional.terls)
exercise simultaneous misses, listener failures and isolation between scopes.

## Match a draft by selected fields

Use a generated match when the lookup depends on several draft fields.
Supply each value once, in the draft.

```terlan
let selection = ProductMatch().warehouse().description();
let draft = NewProduct("mug", "main")
    .with_description(Some("Stoneware"))
    .with_quantity(12);
selection.update_or_create(storage, project, draft)
```

Turlo looks up the first product in the project with warehouse `main` and
description `Stoneware`, ordered by primary key. On a hit, the product keeps
its code and receives the new quantity at the observed revision. On a miss,
Turlo inserts the draft with code `mug`. Use `selection.find_or_create` to
leave an existing record unchanged. Both return the stored record and a
`created` flag.

Only comparable draft fields have selectors. Repeated selectors count once.
Supply `None` explicitly to match SQL null. Omitting a selected field or
choosing no fields returns `ProductMissingMatch` before storage opens.
Database-generated IDs, private codec fields and vectors have no selector.

Pass a creation pipeline after the draft to `find_or_create`. For
`update_or_create`, pass both creation and update pipelines after the draft.
Changing a match field during preparation returns `ProductMatchChanged`.
Assigning one in an update hook returns `ProductProtectedEdit`. A competing
edit can return `RevisionConflict`.

**Only a database constraint prevents concurrent duplicates.** With an
applicable unique constraint, a skipped insert triggers a fresh lookup
and the losing attempt's preparation writes roll back. If no record
matches after the skip, Turlo reports `ProductMatchConflict`. Without a
unique constraint, two concurrent misses can both insert. A match selector
cannot be passed as an upsert target. See the [draft checks](../examples/inventory/scripts/VerifyMatches.terls)
and [two-writer tests](../examples/inventory/scripts/VerifyConditional.terls).

## Update or delete a selection

Use the same scoped query for reads and writes. For example, deduct one
unit from each available product at a warehouse and return the new records.

```terlan
let available = products.query()
    .filter(Product.by_warehouse("west"))
    .filter(Product.field_quantity().greater_than(0))
    .order_by_quantity(descending = true);
available.update_returning(ProductChange().add_quantity(-1))
```

| Query method | Successful result |
| --- | --- |
| `update_all(change)` | Number of rows updated |
| `update_returning(change)` | Updated records ordered by their new values |
| `update_returning_first(change)` | First updated record in the new order, or `None` |
| `delete_all()` | Number of rows removed |
| `delete_returning()` | Removed records ordered by their original values |
| `delete_returning_first()` | First removed record in the original order, or `None` |

**Without filters, these operations affect every row in the bound scope.**
The mapper binds the scope independently of all predicate groups. Each
method runs one SQL statement. List results include every affected record,
even those that left the filter. With no matches the count is zero, the list
is empty and the first result is `None`. Use a count method if you only need
the total.

Every updated row advances one revision and receives the usual managed
timestamp when configured. Add `filter(Product.by_revision(expected))`
to skip rows whose revision changed. An empty change returns an error
before issuing SQL. A constraint failure rolls back the whole statement.
Use a transaction for changes that must commit together.

`add_quantity(delta)` uses the stored value in the database. Like
`set_quantity(value)`, it replaces the previous assignment to the same field.
A zero delta leaves the change untouched. Both forms also work with
revision-checked single-record edits. Selection writes notify query listeners
once on successful execution, including a zero count. They skip record
callbacks. See the [PostgreSQL checks](../examples/inventory/scripts/VerifyBulkWrites.terls).

## Update every match or insert one draft

Set the quantity for every product in a warehouse. If the warehouse has
no products in this project, create its first one.

```terlan
products.query().filter(Product.by_warehouse("west")).update_or_insert(
    ProductChange().set_quantity(10),
    NewProduct("starter", "west"))
```

The result counts rows written in one statement. Supply the insert key and
required attributes in the draft. The filter only selects existing rows.
Absolute setters override the draft on insert. Relative changes such as
`add_quantity(2)` apply only to existing rows. An empty `ProductChange()`
inserts on a miss and returns zero on a hit without advancing any revision.

Like `update_all`, this operation skips record callbacks. Concurrent misses
can both insert unless a unique constraint prevents it. Use `upsert` when
the database should resolve a unique key conflict.

## Return the first affected row

**Both methods change every matching row.** PostgreSQL applies `LIMIT 1`
to the result of the write. To reserve one unit of a specific product, filter
on its unique key and require positive stock in the same statement.

```terlan
products.query()
    .filter(Product.by_code("mug"))
    .filter(Product.field_quantity().greater_than(0))
    .update_returning_first(ProductChange().add_quantity(-1), Product.column_quantity())
```

`Ok(Some(0))` means this reservation took the last unit. `Ok(None)` means
no row matched both conditions in this scope. Database and decoding errors
return `Err(reason)`. The [concurrency checks](../examples/inventory/scripts/VerifyAdjustments.terls)
exercise competing updates and deletes on the same row.

Both `update_returning_first(change, projection)` and
`delete_returning_first(projection)` return `Result[Option[T], Error]`.
Omitting the projection returns the full record inside the option.
For a nullable column, `Ok(Some(None))` means the row existed and the
column held SQL NULL. Ties use the scoped key order. Decoding happens
after PostgreSQL executes the write. When a decoding failure must undo
the write, bind the mapper to a transaction connection and return the
error from its callback. The [rollback example](../examples/inventory/scripts/VerifyProjections.terls)
tests this with a rejected delete result.

## Return selected columns from a write

Pass the same projection you use with `select` as the last argument.
For example, read the database defaults for a new product or return just
the updated stock levels for a warehouse.

```terlan
let stock = Product.column_code().and_select(Product.column_quantity());
products.create(NewProduct("mug", "west"), stock)
```

```terlan
let available = products.query().filter(Product.by_warehouse("west"))
    .filter(Product.field_quantity().greater_than(0));
available.update_returning(ProductChange().add_quantity(-1), stock)
```

For a projection of type `T`, `create(draft, projection)` returns
`Result[T, Error]`. Both `update_returning(change, projection)` and
`delete_returning(projection)` return `Result[List[T], Error]`. Use
`.map(...)` on a projection to construct an application type. The compiler
checks that every projected column belongs to the model.

The database orders the results even when you omit the sort columns and
the key. Only the requested values and any required null markers cross
the connection. A single statement performs each write. Database and
decoding errors propagate to the caller. Use a transaction when a later
failure must undo the change. See the [PostgreSQL examples](../examples/inventory/scripts/VerifyProjections.terls).

## Adjust one integer atomically

The mapper generates an `adjust_` method for each non-null integer on
the write list. A reservation can check availability and decrement a
specific product in a single PostgreSQL update.

```terlan
let available = products.query().filter(Product.field_quantity().greater_than(0));
available.adjust_quantity(code, -1)
```

The signed delta, key, scope and filters are bound parameters. Add
`.filter(Product.by_revision(expected))` to require an observed revision.
A successful adjustment returns `Ok(true)` and advances the revision once.
A missing key, failed filter, or zero delta returns `Ok(false)`. A zero
delta skips SQL. Overflow and database constraint violations return
`Err(error)`. Query listeners observe successful statements, including
those matching zero rows. The operation does not load a model or call
record listeners.

The [reservation handler](../tests/stock/Stock.terl) binds the mapper to a
transaction and checks a scoped grant in the same statement. It publishes
only after a successful adjustment. A publication failure rolls back the
write. See [the database checks](../examples/inventory/scripts/VerifyAdjustments.terls)
for stale revisions, scope checks and failed writes.

The [stock card](../tests/stock/views/ProductCard.terl) displays state from its
live subscription. Its reservation handler returns JSON for both success and
failure. AngularTS treats a text response as replacement content by default,
so a plain-text error would replace the button label.

## Insert a batch and reload snapshots

Use a session for one transaction across the entire batch. One project can
supply a list of ordinary generated drafts.

```terlan
Product.create_many_in(storage, project, [
    NewProduct("m6", "main"),
    NewProduct("m8", "main").with_description(None),
    NewProduct("m10", "west").with_quantity(7)
])
```

The generated PostgreSQL statement binds one JSON array. It uses
`MERGE ... RETURNING` and the input ordinal to return snapshots in input
order, including assigned keys and defaults. Inventory's first product gets
the default description. The second explicitly stores SQL NULL. An empty
batch returns `Ok([])` without opening storage.

Pass a projection as the fourth argument when you only need selected values.
For example, collect each product code and the quantity PostgreSQL stored.

```terlan
let stock = Product.column_code().and_select(Product.column_quantity());
Product.create_many_in(storage, project, [
    NewProduct("mug", "main").with_quantity(7),
    NewProduct("cup", "main")
], stock)
```

The result is `Result[List[{String, Int}], Error]`. Use `stock.map(...)`
to return an application type. The statement returns only the selected
columns and their null markers. The session checks that every draft
produced a row and decodes the values before committing. A constraint
failure, suppressed insert or decoding error aborts the batch. With
`TransactionSession(connection)`, propagate the error from the owning
transaction callback to roll back. Query listeners see one successful
statement. Projected batches skip record callbacks. See the
[database checks](../examples/inventory/scripts/VerifyProjections.terls).

For events or multiple authorized scopes, pair each draft with its scope.

```terlan
let rows = [{project: draft.project, input: NewTaskRow(draft.title)} | draft <- drafts];
TaskRow.create_many_with(storage, rows, TaskCreated)
```

The [task store](../examples/tasks/src/tasks/Store.terl) supplies the outbox
listener. It runs once per inserted row in input order on the same connection.
A database, decoding or listener error rolls back the batch and its events.
Use `TaskRow.create_many_on(connection, rows, TaskCreated)` inside an existing
transaction and return any error to its caller. The operation materializes
the batch in memory. Keep batches bounded. The database checks use PostgreSQL 18.
The database returns one ordered JSON array. Generated code decodes the
stored fields locally so each column does not require a separate call to
the PostgreSQL worker. Listener statements still count toward its request budget.

Use `products.reload(record)` to read a fresh immutable snapshot after an edit.
The old record keeps its original revision. A deleted row or a record from
another scope returns `Ok(None)`. A database failure returns an error.

## Prepare new records

Use a generated creation pipeline to normalize or reject inputs before
insertion. The caller supplies the authorized scope separately.

```terlan
import turlo.database.PostgresSessions.Creating.
import inventory.Warehouse.{NewWarehouse, WarehouseCreation}.
import std.core.{Error, Result}.
import std.core.Option.Some.
import std.core.Result.{Ok, Err}.
import std.db.Postgres.Connection.

type RequireLabel.
type MissingLabel.

impl Creating[String, NewWarehouse] for RequireLabel {
    (_rule: RequireLabel) creating(_connection: Connection, _tenant: String, draft: NewWarehouse): Result[NewWarehouse, Error] ->
        when { Some(label) <- draft.label(); true <- label != "" }
        else { _ -> Err(Error(MissingLabel, "Supply a warehouse label")) };
        Ok(draft.with_label(label.uppercase())).
}.
```

```terlan
let hooks = WarehouseCreation().prepare(RequireLabel).listen(audit);
hooks.create_in(storage, tenant, NewWarehouse("west", "West"))
```

For a batch, call `hooks.create_many_in(storage, rows)` with entries such as
`{tenant: tenant, input: draft}`. Each preparer receives the preceding
result. All drafts pass preparation in input order before one SQL insert.
Listeners see the stored records in input order before commit. Empty input
skips storage. Errors roll back the call, including database writes on the
supplied connection. External effects require separate after-commit handling.

Each draft reader returns an optional input. For nullable fields, `None`
means omitted and `Some(None)` means explicit SQL NULL. A JSON null remains
`Some(Some(Json.null()))`. See the [PostgreSQL tests](../examples/inventory/scripts/VerifyCreation.terls).
These hooks apply to calls using the pipeline, including
[conditional creation](#create-a-record-only-when-missing). Direct mapper
inserts and upserts retain their own callback behavior.

## Use a model in a request

For repeated work in one actor, call `storage.pooled(Database.connect_default)`
once and pass the returned session to generated operations. It retains the
database name and listeners. If you already have a pool, use
`PooledSession(pool)` from `turlo.database.PostgresSessions`. Each operation still gets its own
transaction. Keep the pool and bound session in the actor that opened them.
For shared HTTP configuration, pass the URL and authorize first. Each
separate URL-backed operation opens a new pool that lives until actor exit,
so avoid using a URL-backed session in a loop.

Import `turlo.database.PostgresSessions.Session`. The generated mapper supplies the
registered PostgreSQL connector. Constructing a session opens no connection. Authorize the project
and validate the input before calling the generated operations.

```terlan
let storage = Session(url = settings.database_url);
let key = {project: editor.project, code: code};
Product.update_in(storage, key, revision, ProductChange().set_quantity(quantity)).
```

`Product.find_in(storage, key)` returns an optional snapshot.
`Product.delete_in(storage, key, revision)` returns the removed snapshot.
Each URL-backed operation gets a separate transaction and applies the current request
budget before the statement and commit. A missing URL returns
`StorageUnconfigured`. A stale revision and an absent row remain distinct
from a storage failure. See the [inventory checks](../examples/inventory/scripts/VerifyModels.terls).

For writes that must commit together, use one
`storage.run[T](Database.connect_default, body)` callback. Import
`TransactionSession` to reuse its connection across
generated operations. For example, the callback can create a warehouse
and a product that refers to it.

```terlan
let current = TransactionSession(connection);
when { Ok(_) <- Warehouse.create_in(current, project, NewWarehouse("main", "Dock")) }
else { Err(error) -> Err(error) };
Product.create_in(current, project, NewProduct("bolt", "main"))
```

The borrowed session refreshes the request budget before each operation.
It stays inside the owning actor and callback. Asking it for a separate pool
returns `TransactionBound`. The owner commits when the callback succeeds.
Return `Err(Error(...))` to undo earlier writes. For additional direct SQL,
call `PostgresSessions.limit(connection)` before each statement.
See the [transaction checks](../examples/inventory/scripts/VerifyTransactions.terls).

Run `make test-inventory-deadline` with Docker to check cancellation through
the HTTP host. A [test-only route](../examples/inventory/tests/deadline/Http.terl)
in a temporary copy of inventory creates a warehouse and a product in one
transaction. The test measures the remaining statement timeout on both
inserts, disconnects a client during the second write and retries the same
keys after removing the delays. The regular inventory server has no such route.

---

Previous · [Inserts and upserts](writes.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Model lifecycle](listeners.md)
