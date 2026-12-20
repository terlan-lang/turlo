[Documentation](REFERENCE.md) / Relationships and writes

# Defining relationships

## Summarize children for each parent

Select a child column and the relationship that identifies its parent.
For example, summarize positive stock for a page of warehouses.

```terlan
let quantity = Product.field_quantity();
let stock = quantity.stats_for_warehouse([quantity.greater_than(0)]);
warehouses.query().with_stats(page, stock)
```

Each item in the returned page contains `record` and `stats`.
The summary exposes `count`, `exists`, `minimum`, `maximum`, `sum`
and `average`. The count includes every matching product. The measures
ignore SQL NULL and return `None` if no values remain. A sum of zero
is `Some(0)`. Integer overflow fails the read. PostgreSQL selects the
parent page before computing measures, so other pages cannot overflow
this one. The total counts parents, including those without children.

Use `exact()` on an integer report when a sum may exceed the range of
`Int` or the application needs a fractional average without rounding.
The same selection works for a page and an existing batch.

```terlan
let exact = stock.exact();
warehouses.query().with_stats(page, exact)
```

`item.stats.count` counts all matching children. `item.stats.exists`
indicates whether any matched. `item.stats.summary` contains the
[exact integer summary](collections.md#preserve-exact-integer-totals-and-averages)
or `None` if there were no non-null values. Its own count excludes SQL NULL.
Use `warehouses.load_stats([west, main, west], exact)` to keep input order
and repeated parents.

Use the same report on records already in memory. A text column offers
count, existence and both extrema. An empty string remains `Some("")`.

```terlan
let notes = Product.field_description().stats_for_warehouse();
warehouses.load_stats([west, main, west], notes)
```

Each operation issues one SQL statement regardless of parent count.
An empty batch skips SQL. Repeated records keep their positions and
receive identical summaries. Records outside the mapper's scope receive
zero matches. Use `stats_for_backup()` to summarize the backup relationship
instead. The compiler checks the report's parent type.

## Pick one child per parent

Select the product with the largest quantity in each warehouse.

```terlan
let best = products.query().order_by_quantity(true).via_warehouse();
best.first(warehouse_keys)
```

`first` returns one optional record per input key. Ties use ascending
product code. Add `.order_by(ProductDescending)` before `.via_warehouse()`
to reverse the tie-breaker. Use `best.find(warehouse.key)` for a single
parent. A filtered, missing or out-of-scope match yields `None`.
The ordering selects a winner even when multiple rows qualify. For a
relationship that guarantees uniqueness, use the generated one-to-one
lookup below.

## Select children through another model

To load reservations for warehouses, follow the product foreign key
through products belonging to those warehouses. Filter the intermediate
products before selecting the reservations.

```terlan
let stocked = Product.from_warehouse([Product.field_quantity().greater_than(0)]);
let bookings = reservations.query().via_product().through(stocked);
bookings.all(warehouse_keys)
```

Apply terminal filters and ordering on `reservations.query()` before
`via_product()`. Each of these operations runs one statement on the
reservation mapper's connection, inheriting its scope and listeners.

| Call | Result for each warehouse |
| --- | --- |
| `bookings.all(keys)` | All matching reservations in query order |
| `bookings.page(keys, page)` | An independent offset and limit across all its products |
| `bookings.first(keys)` | One optional reservation across all its products |
| `bookings.find(key)` | One optional reservation for a single warehouse |

Empty input skips SQL. Repeated keys retain their original positions.
Missing or foreign keys yield empty groups or `None`. The compiler checks
the intermediate model even when two record types share the same key
shape. See the [PostgreSQL examples](../examples/inventory/scripts/VerifyPaths.terls).

## Write through a parent

For a writable foreign key, the generator builds a child constructor
that takes the remaining required fields. Supply the scoped parent key
once, even when the child and parent use different column names.

```terlan
import inventory.Product.ProductForWarehouse.

products.create_many_for_warehouse(north.key, [
    ProductForWarehouse("mug").with_description(Some("blue")),
    ProductForWarehouse("cup").with_quantity(8)
])
```

The batch runs in one statement and returns records in input order.
Unspecified values use database defaults. A constraint failure rolls
back the whole batch. A foreign parent scope returns an error with code
`InvalidParentScope` before SQL. An empty batch skips storage.

For one child, use

```terlan
products.create_for_warehouse(north.key, ProductForWarehouse("jar"))
```

These mapper methods report queries. For record callbacks, pass the
scoped inputs from `ProductForWarehouse("jar").relate(north.key)` to
`Product.create_many_on` or `Product.create_many_with`. Binding a parent
with `relate` performs no SQL.

Read the current foreign key directly from a snapshot with
`record.value.warehouse_key()`. Nullable links return an optional key,
including when their targets have never been loaded. To change ownership,
pass the record and a scoped parent key to the mapper.

```terlan
reservations.associate_product(reservation, product.key)
```

Use `reservations.detach_product(reservation)` to clear the optional
link. Both operations return a fresh record. Pass that result to the next
edit. A stale record returns `RevisionConflict` and an out-of-scope
record or parent returns `MissingRecord`. Read-only links expose no
association writers. Required references have no detach method.

## One-to-one relationships

Each product can have one specification per project. The mapping declares
`--belongs-to product=Product`. The database enforces
`UNIQUE (product_code, project)`, so the generator also exposes a singular
lookup in the inverse direction.

```terlan
let specs = Specification.bind(pool, project);
specs.find_for_product(product.key)
```

The result contains an optional specification. Pass a list of filters as
the second argument to restrict matches. For a batch, call
`specs.one_for_product(keys)` once. Repeated keys keep their positions.
Missing, excluded and out-of-scope rows return `None`. Empty input skips SQL.
Use `specs.query().include_all().load_one_for_product(keys)` to load nested
links across the batch.

Turlo checks ordinary primary key and unique constraints on the physical
link column alone or paired with the scope in either order. Wider keys
and partial indexes do not qualify. If a lookup returns multiple records
for one key, Turlo reports `MultipleRelatedRecords`.

## Many-to-many relationships

The [inventory join table](../examples/inventory/db/migrations/20261213000009_stock_locations.sql)
links products to warehouses. Each row has an identity key and revision.
The two required foreign keys share a project. A unique constraint covers
the project and both references in any order. Map both links with
`--belongs-to` and allow writes to both fields. The first link owns the
set. Any additional writable fields must be nullable or have database
defaults so that key-only operations can create a link.

```terlan
let stock = Stock.bind(pool, project);
stock.sync(product.key, [main.key, west.key])
```

Use `attach` to add keys, `detach` to remove specific keys and `sync` to
replace the set. Use `toggle` to flip membership for just the listed keys.
Each distinct key flips once. Newly attached rows receive database defaults.

```terlan
stock.toggle(product.key, [main.key, west.key])
```

Set operations return sorted lists of scoped keys in `attached`, `detached`
and `updated`. Only `sync_with` can return a nonempty `updated` list.
An empty list clears the set for `sync` and `sync_with`. For `attach`,
`detach` and `toggle` it leaves the set intact. A cross-project key fails
before SQL. A foreign key error rolls back the whole statement. For concurrent
writers use the [owner lock](#serialize-concurrent-link-changes) on every write.

The [stock attributes](../examples/inventory/db/migrations/20261213000012_stock_attributes.sql)
belong to a product at a specific warehouse. Turlo generates a
`StockPivot` constructor and typed setters for those attributes.

```terlan
import inventory.Stock.StockPivot.

let shelf = StockPivot(west.key).with_bin(Some("A-1")).with_priority(3);
stock.attach_with(product.key, [StockPivot(main.key), shelf])
```

This inserts both links in one statement. The main warehouse gets the
database defaults. Existing links remain untouched and the first draft
for a repeated key wins. To clear the bin while preserving priority, use

```terlan
stock.update_link(product.key, StockPivot(west.key).with_bin(None))
```

A successful update advances the link revision once. A missing link or
empty edit returns `Ok(false)`.

To keep the main warehouse, set the west warehouse priority and remove
all other links, pass the desired set to `sync_with`.

```terlan
stock.sync_with(product.key, [
    StockPivot(main.key),
    StockPivot(west.key).with_priority(5)
])
```

This uses PostgreSQL 18's old and new rows in `RETURNING` to distinguish
inserts from edits in one statement. The first draft per key wins. If
both links already exist, main keeps its revision and west advances once
while retaining its bin. A setter counts as an edit even when the value
is unchanged.

To read attributes and warehouses together in two queries, order the links
and include their targets.

```terlan
stock.query().order_by_priority().include([Stock.warehouse_link()]).load_for_product(products)
```

Each row exposes `row.record.value.priority` and `row.warehouse`.

Read the relationship in either direction. The result contains a list per
input key, including empty and repeated groups. Each call runs at most two
queries, one for join rows and one for matching targets.

```terlan
stock.warehouse_for_product(products, [Warehouse.by_label("Annex")])
```

```terlan
stock.product_for_warehouse(warehouses)
```

Pass lists of scoped keys. To inspect the join rows themselves, use
`stock.for_product(products)` or `stock.for_warehouse(warehouses)`.

### Serialize concurrent link changes

When two requests can replace or toggle links for the same owner, use the
generated set receiver on every competing write. Supply the session and
an authorized owner key once.

```terlan
let links = StockSet(storage, product.key);
links.sync_with([StockPivot(west.key).with_priority(5)])
```

The same API handles mixed subject keys.

```terlan
TaggingSet(storage, tag.key).sync([
    ItemSubjectKey(product.key),
    LocationSubjectKey(warehouse.key)
])
```

At PostgreSQL's default `READ COMMITTED` isolation, each mutation locks
the scoped owner with `SELECT … FOR UPDATE` and runs the change in a
second statement. A waiting replacement sees the preceding commit even
when the set was initially empty. A missing owner returns an error with
code `MissingRecord`. Keys from a different scope fail before SQL.

Use `attach`, `detach`, `sync` and `toggle` with the same lists as the
mapper methods. Joins with attributes also support `attach_with`,
`sync_with` and `update_link`. Each call on a pooled session owns a
transaction. A borrowed transaction uses a savepoint and retains the
lock after success until the outer transaction ends.

Direct mapper calls bypass this protocol. A transaction using a fixed
snapshot cannot rely on the fresh read after waiting. If locking several
owners in one transaction, acquire them in a consistent order.

### Create and link new records

When the related mapper is writable, Turlo generates a constructor for
creating targets and their join rows together. Supply a session and the
authorized owner's scoped key. All new rows inherit the owner's scope.

```terlan
import inventory.Stock.StockToWarehouse.
import inventory.Warehouse.NewWarehouse.

let locations = StockToWarehouse(storage, product.key);
locations.create_many([
    NewWarehouse("west", "West"),
    NewWarehouse("east", "East")
])
```

Use `locations.create(draft)` for a single record. The inverse constructor
is `StockToProduct(storage, warehouse.key)`. A nonempty batch uses one
target insert and one link insert, plus transaction control and any
listener work. Targets return in input order. Links use the returned
keys and database defaults. An empty batch skips storage.

`create_with(draft, listener)` and `create_many_with(drafts, listener)`
run the target's `Created` listener in input order before inserting the
links. Write audit rows on the supplied connection to include them in
the transaction. A target, listener or link failure rolls back the call.
Inside an existing transaction, `Session.atomic` uses a savepoint so
the caller can handle the error and keep earlier database work.

Use `targets.create_prepared(draft, hooks)` or
`targets.create_many_prepared(drafts, hooks)` to apply the target's
[creation hooks](updates.md#prepare-new-records) in the owner's scope. The link
uses the key returned by the database.

---

Previous · [Subqueries and joins](joins.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Loading relationships](loading.md)
