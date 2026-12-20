[Documentation](REFERENCE.md) / Relationships and writes

# Inserts and upserts

## Compare and copy records

```terlan
import turlo.orm.Records.{Loaded, keys}.

let unchanged_key = original.same_record(revised);
let selected = keys([original, revised, other]);
```

`same_record` compares the complete scoped key of two loaded records of
the same model. It ignores revision and field changes. `keys` preserves
input order and duplicates. Both operations run in memory.

Use the snapshot's `replicate` method to prepare an insert draft.

```terlan
let draft = product.value.replicate("mug-blue").default_quantity();
products.create(draft.with_description(Some("Blue mug")))
```

Only writable fields are copied. The destination mapper supplies the
scope. Use a new key for caller-assigned IDs. For database-generated
identities use `delivery.value.replicate()`. Revision, managed timestamps,
read-only fields and loaded relationships stay out of the draft.

Setters can replace copied values, including required values. An optional
column's `default_*` method removes the assignment so PostgreSQL applies
its default. For example, `default_description()` selects the database
default while `with_description(None)` writes SQL NULL. The last call wins.

## Write a scoped record

Import `inventory.Product.{NewProduct, ProductChange}` and
`turlo.orm.Records.Loaded`. Each expression below returns a result. In a
transaction, propagate failures to the transaction callback's caller so the
driver can roll back.

| Expression | Behavior |
| --- | --- |
| `products.create(NewProduct("m6", "main"))` | Bind the scope and insert the code and warehouse. Return the stored row with its database-assigned description, quantity and revision. |
| `products.create(NewProduct("m8", "main").with_description(None))` | Explicitly insert SQL NULL instead of using the description default. |
| `record.update(ProductChange().set_quantity(6), products)` | Change only quantity and advance the revision. Use the returned snapshot for the next edit. |
| `record.delete(products)` | Delete only the observed revision and return the removed snapshot. |
| `products.upsert(NewProduct("m6", "main").with_quantity(8), Some(3))` | Insert a missing product or update a product at revision 3 within the bound scope. |

The generator requires a default for `revision`. It rejects write lists that
include keys, revision, generated columns or fields outside the projection.
Include every required column without a database default. The create
constructor takes the key followed by these required fields in write-list
order. Optional setters return new inputs and the last assignment wins.
On edit, omitting a setter preserves that column. An empty edit fails.

With a selected value to update, `upsert` uses one PostgreSQL
`INSERT ... ON CONFLICT` statement. The insert branch uses the database
defaults for omitted values.
The update branch preserves omitted values and increments the stored
revision once. Pass `Some(revision)` to compare before updating or `None`
to allow an unconditional update. A stale revision returns `RevisionConflict`.
The guard applies only to existing rows. Use `record.update` if a deleted
record must stay deleted. A database-generated identity cannot serve as a
caller-assigned conflict key.

Each revision-checked record update or delete locks the scoped candidate and checks its revision
in one statement. A stale snapshot returns `RevisionConflict`. A deleted row
or mismatched scope returns `MissingRecord`. Database errors remain errors.
Check the actor's permission before calling a write method. Column selection
alone does not authorize an operation. The mapper builds write statements
from generated field names and binds all caller values as parameters.

From Turlo run `make test-models` for offline generation and `make test-models-db`
for a disposable PostgreSQL 18 database. Both targets can use the adjacent
PostgreSQL checkout to resolve the example's pin.

## Insert from a typed query

Populate stock locations for products with positive quantities. Bind the
destination mapper to the authorized project once.

```terlan
import inventory.{Product, Stock}.
import inventory.Stock.StockFrom.

let stock = Stock.bind(connection, project);
let available = Product.rows([Product.field_quantity().greater_than(0)]);
let locations = StockFrom(Product.source_code(), Product.source_warehouse());
stock.insert_from(available, locations)
```

`rows` accepts the model's filters. Calling `Product.rows()` selects all
products in the destination scope. The mapper executes one PostgreSQL
`INSERT … SELECT` on its bound pool or transaction and returns the inserted
count. It binds the same scope on both sides. A constraint failure rejects
the whole statement. Query listeners see one successful statement. Record
callbacks do not run.

`StockFrom` takes the same required fields as `NewStock`. The compiler checks
the source model, scope type, field types and nullability. Supply optional
columns with the generated `with_…` methods. Omitted columns keep their database
defaults. A nullable source passes SQL NULL through to a nullable destination.
Use `as_optional()` to supply a required source to a nullable destination.

```terlan
let times = DeliveryFrom(Warehouse.source_created_at())
    .with_received_at(Warehouse.source_updated_at().as_optional());
deliveries.insert_from(Warehouse.rows([Warehouse.by_depot("north")]), times)
```

The [inventory checks](../examples/inventory/scripts/VerifyInsertFrom.terls)
use physical timestamps and mapped columns directly. A Terlan callback
applied by `Projection.map` runs after reading rows and cannot run in this
statement.

### Insert from a join

Give each product with positive stock a specification containing its
warehouse label. Filter the two sources independently. The join uses
equality between keys of the same storage type.

```terlan
import inventory.{Product, Specification, Warehouse}.
import inventory.Specification.SpecificationFrom.

let available = Product.rows([Product.field_quantity().greater_than(0)]);
let places = Warehouse.rows([Warehouse.by_label("North")]);
let pairs = available.join(Product.source_warehouse(), places, Warehouse.source_depot());
let code = pairs.left(Product.source_code());
let mapping = SpecificationFrom(code, code, pairs.right(Warehouse.source_label()));
Specification.bind(connection, project).insert_from(pairs, mapping)
```

`left` and `right` identify the source of each column in the inner join.
Only matched rows contribute. Reusing the same source column in two
destinations is valid. Both selections use the destination scope and
their filters receive distinct parameter slots.

### Insert grouped results

Group a single source or the join above. This example uses a product
code equal to the warehouse key for each summary row. It requires those
codes to be free in the destination.

```terlan
import inventory.Product.ProductFrom.

let totals = pairs.group_by(pairs.right(Warehouse.source_depot()));
let quantity = totals.sum(pairs.left(Product.source_quantity()));
let summary = ProductFrom(totals.key(), totals.key()).with_quantity(quantity);
Product.bind(connection, project).insert_from(totals, summary)
```

`key()` keeps the grouping column's type and nullability. `count()`
counts rows. `sum(column)` accepts a required integer and checks the
result against PostgreSQL bigint capacity. Empty input creates no groups.
A duplicate key or overflow rejects the entire insert. The destination
listener sees one statement even when the join feeds an aggregate.

Existing generated models need the current `rows` renderer for composition.
It receives preceding parameter bindings as its third argument.

## Choose which fields an upsert can change

Use the generated selector to separate the insert draft from the fields
that may replace existing values. A stock import can supply a warehouse
for a new product while leaving an existing product in its current warehouse.

```terlan
import inventory.Product.{NewProduct, ProductUpdates}.

let draft = NewProduct("mug", "west").with_quantity(8);
products.upsert(draft, None, only = ProductUpdates().quantity())
```

On a miss this inserts the full draft. On a hit it changes quantity and
advances the revision once. Managed timestamps follow the usual update
rules. Chain fields to allow more changes, for example
`ProductUpdates().description().quantity()`. Only writable fields have
methods. Repeating a field keeps the last rule. The primary key, scope
and selected conflict key stay fixed.

Omitting `only` selects every supplied writable field outside those keys.
With draft selectors, an omitted optional value preserves the stored value. An explicit `None`
clears a selected nullable field. Passing `only = ProductUpdates()` leaves
an existing row and its revision unchanged. When the selection has no
supplied edits, Turlo uses `find_or_create` and checks any expected
revision on a hit. A primary-key draft containing only the key still
requires an explicit empty selection to opt into this behavior.

The [PostgreSQL examples](../examples/inventory/scripts/VerifyUpserts.terls)
cover the generated SQL, concurrent writers, constraint errors and rollback.

## Combine incoming and stored quantities

When a delivery adds eight mugs, supply eight in the draft and select
`Add` for the conflict branch.

```terlan
import inventory.Product.{NewProduct, ProductUpdates}.
import turlo.orm.Inserts.Add.

let delivery = NewProduct("mug", "main").with_quantity(8);
let restock = ProductUpdates().quantity(Add);
products.upsert(delivery, None, only = restock)
```

An insert starts at eight. If the stored quantity is five, PostgreSQL
adds eight in the same statement and returns a record with quantity thirteen. Concurrent
deliveries each add to the value current when their update runs. Pass
`Some(revision)` to reject a stale update, or reuse the selector in
`products.upsert_many(deliveries, only = restock)`.

The generated selector for a non-null integer accepts these atoms from
`turlo.orm.Inserts`.

| Operation | Value on conflict |
| --- | --- |
| `Replace` (default) | Incoming value |
| `Add` | Stored plus incoming |
| `Subtract` | Stored minus incoming |
| `Minimum` | Smaller value |
| `Maximum` | Larger value |

Omitted quantities keep their stored values. The last rule for a column
wins, so `restock.quantity()` restores replacement. An update advances
the revision even when a minimum or maximum keeps the current value.
Overflow or a constraint violation rejects the entire statement. Retrying
a successful addition applies it again.

## Use constants and other columns on conflict

Use the draft to describe an insert and the selector to describe a conflict.
For example, move an existing product to the incoming warehouse, remember
its old warehouse in the description and add three to its stock.

```terlan
import inventory.Product.
import inventory.Product.{NewProduct, ProductUpdates}.
import turlo.orm.Inserts.{Add, Stored}.

let changes = ProductUpdates()
    .warehouse()
    .description_from(Product.source_warehouse().as_optional(), Stored)
    .quantity_value(3, Add);
products.upsert(NewProduct("mug", "west"), None, only = changes)
```

On insert the description and quantity receive their database defaults.
On conflict, `Stored` reads the row before any changes. `Incoming` reads
the proposed insert, including defaults for omitted columns. The source
must belong to the same model and have a compatible storage type.
`as_optional()` widens a required source for a nullable destination.

The generated `_value` selector takes the field's normal input type.
For example, `description_value(None)` clears the stored description.
Constants use bound parameters once per statement. Explicit `_value` and
`_from` rules apply even if the draft omits the destination. They cannot
change the scope, primary key or selected conflict key. Both selectors
accept the arithmetic operations above for required integer destinations.

## Upsert a batch

Use one statement to insert new products and refresh existing quantities.
The result counts inserted and updated rows.

```terlan
let mug = NewProduct("mug", "main").with_quantity(8);
let cup = NewProduct("cup", "main").with_quantity(3).with_description(Some("Blue"));
products.upsert_many([mug, cup], only = ProductUpdates().quantity())
```

New rows receive the whole draft, including the cup's description.
On a match, only quantity changes and the revision advances. Pass
`ProductUpdates()` to skip conflicts on the chosen key. Omit `only` to
update all supplied writable fields outside the primary and conflict keys.

Each draft must supply the same set of fields selected by draft rules, in any
order. Otherwise Turlo rejects the batch before issuing SQL. Other fields
can vary and use database defaults when absent. An empty batch returns
`Ok(0)` without a query. To match an alternate key, pass its generated
atom after the drafts, as in `specs.upsert_many(drafts, SpecificationByProduct)`.

PostgreSQL rejects attempts to update one row twice in the same statement.
A statement error rolls back every row in the batch. The mapper uses its
bound transaction and emits one query notification. Record callbacks do
not run. Use single-draft `upsert` when you need an expected revision.

## Match a different unique key

The inventory table stores one specification per product in each project.
Its primary key uses the project and specification ID. A second constraint
makes the product unique within the project. To match by product, pass the
generated conflict target after the revision argument.

```terlan
import inventory.Specification.{NewSpecification, SpecificationByProduct}.

let draft = NewSpecification("new-id", "mug", "Dishwasher safe");
specs.upsert(draft, Some(2), SpecificationByProduct)
```

On a miss, the new specification gets ID `"new-id"`. On a hit, the stored
ID and product stay unchanged. Only the note changes, and only at revision
2. To restrict updates further, pass `only` after the conflict target.
The same conflict target works with `find_or_create`, `update_or_create` and
their transactional `_with` functions. Pass it after any listeners.
Omitting the selector uses the scoped primary key when available.

An identity table can use a composite unique key. For example, each
product occupies at most one stock location per warehouse and project.

```terlan
import inventory.Stock.{NewStock, StockByProductAndWarehouse}.

locations.find_or_create(NewStock("mug", "main"), StockByProductAndWarehouse)
```

The mapper binds the project. PostgreSQL assigns the ID on creation.
Identity tables require an explicit selector. If the alternate key uses
all supplied fields, `upsert` follows the conditional creation path,
checks any expected revision on a hit and leaves the existing row unchanged.

The generator recognizes immediate `UNIQUE` constraints and standalone
unique B-tree indexes on plain columns. Each key must include the bound
scope and at least one mapped writable field. Partial indexes, expressions,
custom operator classes, included columns, deferred constraints and unscoped
keys do not produce selectors. An unrelated constraint can still reject the
insert. The snapshot describes index definitions. PostgreSQL checks index
validity at execution.

### Match an explicit null

The [catalog alias migration](../examples/inventory/db/migrations/20261213000011_catalog_aliases.sql)
uses `NULLS NOT DISTINCT` on `(external_code, project)`. This permits
one alias without an external code per project.

```terlan
import inventory.CatalogAlias.
import inventory.CatalogAlias.{CatalogAliasByExternal, NewCatalogAlias}.
import std.core.Option.None.

let draft = NewCatalogAlias("local", "Local stock").with_external(None);
CatalogAlias.bind(connection, project).find_or_create(draft, CatalogAliasByExternal)
```

Calling `with_external(None)` explicitly selects the SQL NULL identity.
Omitting `external` leaves the key incomplete and fails before a query.
For a regular unique index like `CatalogAliasByNickname`, several rows
may share SQL NULL. Turlo requires a non-null nickname for that selector.
These rules apply to conditional creation, single upserts and every draft
of a batch. [PostgreSQL examples](../examples/inventory/scripts/VerifyConflictIndexes.terls)
also show a nullable composite constraint and revision checks.

## Skip duplicate inserts

Use the bound mapper for imports where a conflicting row should stay unchanged.
For one draft, `create_or_ignore(draft)` returns `Ok(true)` if PostgreSQL
inserted a row and `Ok(false)` if it skipped the draft.

```terlan
products.create_many_or_ignore([
    NewProduct("mug", "main").with_quantity(3),
    NewProduct("cup", "main").with_description(None),
    NewProduct("mug", "main").with_quantity(9)
])
```

With an empty product table and an existing warehouse, this returns `Ok(2)`.
The mug keeps quantity 3. Repeating the import returns `Ok(0)` and leaves
both revisions unchanged. Each draft can omit different fields. PostgreSQL
applies defaults to omitted columns and stores SQL NULL for explicit `None`.

The mapper binds one scope for the entire batch and runs one
`INSERT ... ON CONFLICT DO NOTHING` statement. **Any applicable unique
constraint or unique index can cause a skip**, including a global one.
Use `find_or_create` when you need the stored record or want unrelated
uniqueness violations to surface. Check and foreign-key errors fail the
whole statement. Propagate errors to the owner of a borrowed transaction.

An empty list skips SQL and returns `Ok(0)`. A successful statement notifies
query listeners once, even if every row was skipped. Record callbacks do
not run. Keep batches bounded because each supplied field uses a parameter.
See the [mixed batch checks](../examples/inventory/scripts/VerifyBulkWrites.terls)
and [competing inserts](../examples/inventory/scripts/VerifyConditional.terls).

---

Previous · [Polymorphic and nested relationships](polymorphism.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Updates and batch writes](updates.md)
