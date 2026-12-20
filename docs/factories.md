[Documentation](REFERENCE.md) / Testing and operations

# Factories and seeding

## Insert drafts without model hooks

When an import already has typed drafts, supply them directly.

```terlan
Product.insert_many_in(storage, "inventory", [
    NewProduct("mug", "w1").with_quantity(12),
    NewProduct("cup", "w1")
])
```

For an existing warehouse, success returns `Ok(2)`. The cup uses the
database default for quantity. The caller supplies one scope for the
entire list. An empty list returns `Ok(0)` without opening storage.

Turlo writes in input order, starting a new statement before exceeding
1,000 rows or 30,000 parameters. The scope consumes one parameter per
statement. Omitted fields use `DEFAULT` and consume none. The list stays
in memory. Query listeners observe the statements. Model hooks, record
decoding and relationship writes are skipped. Use `create_many_in` when
you need the stored records.

All statements succeed or roll back together. A duplicate key aborts
the import. A trigger that suppresses a row produces `IncompleteBatch`.
Inside a borrowed transaction the caller retains earlier work. See the
[boundary and rollback checks](../examples/inventory/scripts/VerifyDirectInserts.terls).

## Insert factory drafts and return the count

For a [direct batch insert](../examples/inventory/scripts/VerifyBulkFactories.terls),
pass a draft factory, the count and an optional starting sequence.

```terlan
let products = Factory((fake: Fake) -> NewProduct(fake.numbered("p"), "w1"));
Product.insert_many_in(storage, "inventory", products, 100, 51)
```

This creates products `p51` through `p150` for an existing warehouse.
The result is `Ok(100)` on success. The factory applies states, sequences
and draft finalizers. It then uses the same [bounded direct insert](#insert-drafts-without-model-hooks)
as a list of drafts.

A count of zero skips storage. Invalid batches return a factory error.
A constraint failure rolls back the batch. If a trigger skips a row,
Turlo rolls back and reports `IncompleteBatch` as the error code.
A borrowed transaction keeps the caller's earlier work.

## Seed related records in one transaction

Use the generated creation pipeline to attach a child factory. This example
creates two warehouses and two products per warehouse.

```terlan
items(site: WarehouseRecord): Factory[ProductForWarehouse] ->
    Factory((fake: Fake) -> ProductForWarehouse(fake.numbered(site.key.depot + "-"))).

let sites = Factory((fake: Fake) -> NewWarehouse(fake.numbered("w"), fake.numbered("Dock ")));
let graph = WarehouseCreation()
    .after_creating(ProductCreation().seed_for_warehouse(items, 2));
graph.seed(storage, "graph", sites, 2)
```

The application chooses product codes. Turlo takes the scope and warehouse
key from each stored parent. `ProductForWarehouse` omits the foreign key.
The child count defaults to one. Each parent starts a fresh sequence.
Attach callbacks to `ProductCreation()` to continue the graph.

`after_creating` accepts a function from the borrowed session and stored
record to `Result[Unit, Error]`. Callbacks run in registration order for
each record before commit. Register dependent writes before callbacks
that read them. The returned list contains the original parent snapshots.
Use the supplied session for all database work so query listeners and
rollback cover every level. A failure rolls back the graph, preserving
earlier work in an outer transaction. External effects cannot be rolled back.

## Return a factory graph with relationships loaded

Use `seed_loaded` to choose which relationships to read after callbacks and
before commit. The [inventory test](../examples/inventory/scripts/VerifyLoadedFactories.terls)
creates a batch of warehouses, their products and each product's reservation.

```terlan
let parts = ProductCreation().after_creating(ReservationCreation().seed_for_product(reservations));
let graph = WarehouseCreation().after_creating(parts.seed_for_warehouse(products, 2));
let path = Product.children_via_warehouse().each(Reservation.children_via_product());
graph.seed_loaded(storage, "inventory", sites, path, 2)
```

Each result has the inserted root snapshot in `record` and the loaded value
in `related`. A collection with no matches is `Some([])`. A missing or
filtered single record is `None`. The root list follows draft order.
Child collections follow their mapper's key order.

`each` loads the next path across the combined child rows and restores
each parent's group. The example uses one product read and one reservation
read for the whole batch. Empty groups skip the next read. A failed load
rolls back both the insert and callback writes. On a borrowed session,
earlier work in the outer transaction survives.

For a unique foreign key, `Specification.child_via_product()` loads the
optional specification of each product. For a many-to-many link,
`Stock.children_via_product().each(Stock.warehouse_path())` keeps each
stock row and its warehouse together, including the link attributes.

## Create a parent for each child

When each product needs its own new warehouse, start with the child creation
pipeline. Turlo generates the method when both sides support creation.

```terlan
let sites = Factory((fake: Fake) -> NewWarehouse(fake.numbered("w"), "Dock"));
let items = Factory((fake: Fake) -> ProductForWarehouse(fake.numbered("sku-")));
ProductCreation().for_warehouse(storage, "graph", sites, items, 2, 3)
```

Both factories start at sequence 3. The result contains two
`ProductWithWarehouse` values. The first pairs `sku-3` with `w3`, the second
pairs `sku-4` with `w4`. Each value holds the product in `record` and its
parent in `warehouse` as `Some(snapshot)`. Turlo uses the keys returned
by the parent insert. It needs no follow-up read.

Use `creating = Some(warehouseHooks)` to customize parent creation and
`branches = [stock_at]` to pass each parent to a nested child callback.
A failure rolls back both batches and their branches together. With a borrowed
transaction Turlo preserves earlier work at the caller's savepoint.

The child draft omits the supplied reference. For an exclusive subject,
choose the method for that branch, such as `AnnotationCreation().for_warehouse`.
Use `reuse_warehouse` for an existing parent or `seed_for_warehouse` to
create several products per new warehouse.

## Reuse stored parents

When warehouses already exist, supply their records once. The generated
writer sets the warehouse key on each product and runs child callbacks
inside the same transaction.

```terlan
import turlo.orm.Factories.Parents.

let sites = Parents(first, second);
let items = Factory((fake: Fake) -> ProductForWarehouse(fake.numbered("sku-")));
ProductCreation().reuse_warehouse(storage, "graph", sites, items, 3, 2)
```

Starting at sequence 2 assigns `sku-2` to the second warehouse, `sku-3`
to the first and `sku-4` to the second. Use `Parents(first)` to share one
warehouse. For a query result matching `[first | rest]`, use
`Parents(first).including(rest)`. Every candidate must belong to the supplied
scope, even when the batch is too short to use all of them. A mismatch
returns `InvalidParentScope` in the error code before any draft or SQL runs.
PostgreSQL checks that the referenced keys still exist at insert time.

## Share a selected parent across branches

Pass the parent rotation once. Each branch receives the warehouse selected
for that product and returns a creation callback. This example writes a
stock link and a note using the same warehouse snapshot.

```terlan
stock_at(site: WarehouseRecord): (Session, ProductRecord) -> Result[Unit, Error] ->
    Stock.attach_warehouse([site.key]).

note_at(site: WarehouseRecord): (Session, ProductRecord) -> Result[Unit, Error] ->
    AnnotationCreation().seed_for_product((item: ProductRecord) ->
        Factory((fake: Fake) -> AnnotationForProduct(item.key.code, site.value.label))).

ProductCreation().reuse_warehouse(storage, "graph", sites, items, 3, 2,
    branches = [stock_at, note_at])
```

Turlo runs the branches in list order for each inserted product before
running the batch's ordinary creation listeners. The parent comes from
the supplied records without an extra query. A preparation hook or database
trigger that changes the selected reference causes `ParentMismatch`.
Returning an error rolls back every branch and the product batch.
For `reuse_subjects`, the branch receives the tagged subject key.

## Seed children across subject types

For a table with an exactly-one constraint on mapped foreign keys, Turlo
generates a common draft when every subject column is writable. The
[annotation example](../examples/inventory/scripts/VerifySubjectFactories.terls)
uses the same local ID for a product and a warehouse. The key variants
distinguish them even when they belong to the same project.

```terlan
let subjects = Parents[AnnotationSubjectKey](
    ProductSubjectKey(part.key), WarehouseSubjectKey(site.key));
let notes = Factory((fake: Fake) ->
    AnnotationForSubject(fake.numbered("n"), fake.numbered("Note ")));
AnnotationCreation().reuse_subjects(storage, "subjects", subjects, notes, 3)
```

The first and third notes belong to the product. The second belongs to
the warehouse. Turlo checks the whole rotation against the requested scope
before building drafts. A failed callback rolls back the mixed batch.
Use `draft.relate_subject(key)` for a single scoped input without a write.

For polymorphic joins, use the join mapper's own key variants. Each new
tag gets both links in one statement. Duplicate keys count once per branch.

```terlan
let links = Tagging.attach_subjects([
    ItemSubjectKey(part.key), LocationSubjectKey(site.key)
]);
TagCreation().after_creating(links).seed(storage, "subjects", labels, 2)
```

## Seed many-to-many links

The [stock example](../examples/inventory/scripts/VerifyPivotFactories.terls)
links products and warehouses. To reuse existing warehouses, supply their
keys to `Stock.attach_warehouse`. Use `StockPivot` to set attributes for
individual links. Duplicate keys keep the first values.

```terlan
let graph = ProductCreation()
    .after_creating(Stock.attach_warehouse([first.key]))
    .after_creating(Stock.attach_warehouse_with([StockPivot(second.key).with_priority(8)]));
graph.seed(storage, "inventory", products, 2)
```

For new warehouses, supply a factory for each product. Turlo pairs the
returned keys with the link attributes in draft order. Neither endpoint
can be set through `StockAttributes`.

```terlan
locations(owner: ProductRecord): Factory[{draft: NewWarehouse, pivot: StockAttributes}] ->
    Factory((fake: Fake) -> {
        draft: NewWarehouse(fake.numbered(owner.key.code + "-"), "Dock"),
        pivot: StockAttributes().with_priority(fake.sequence)
    }).

ProductCreation().after_creating(Stock.seed_warehouse_with(locations, 2))
    .seed(storage, "inventory", products, 2)
```

Use `Stock.seed_warehouse` with a factory of plain warehouse drafts for
database defaults. From a warehouse, use `Stock.seed_product` or
`Stock.seed_product_with`. Each nonempty target batch uses one target
insert and one link insert. A failed link rolls back the whole graph.
The join mapper generates attribute methods only for writable pivot fields.

For a polymorphic join, generate targets from the stored tag in callback
order. Here the warehouse uses the tag's code, so both new products can
reference it. A failure in either callback rolls back the complete graph.

```terlan
sites(tag: TagRecord): Factory[NewWarehouse] ->
    Factory((fake: Fake) -> NewWarehouse(tag.key.code, fake.numbered("Site"))).

goods(tag: TagRecord): Factory[NewProduct] ->
    Factory((fake: Fake) -> NewProduct(fake.numbered(tag.key.code + "-"), tag.key.code)).

TagCreation().after_creating(Tagging.seed_location(sites))
    .after_creating(Tagging.seed_item(goods, 2))
    .seed(storage, "inventory", labels, 2)
```

Use [Seeds](../src/turlo/orm/Seeders.terl) for dependent writes that should commit
together. Each named step takes the supplied `Session` and returns
`Result[Unit, Error]`.

```terlan
Seeds(warehouse).include(Seeds(products)).seed(storage, connect)
```

The [seeder example](../examples/inventory/scripts/VerifySeeders.terls)
shows how to propagate write errors. A failed step stops the sequence
and rolls back an owned transaction. If the caller supplies a borrowed
session, the caller must propagate the failure to roll back. An empty
plan skips the database.

## Supply a custom factory or writer

`FactoryBatch(count = 3, start = 5).make(factory)` builds values through a
`ValueFactory` provider, which receives each sequence number. It performs no
automatic persistence. Use deterministic providers for reproducible test data.
Counts range from 0 to 1000, sequence numbers start at 1 or higher, and sequence
overflow is rejected before generation.

The tasks example provides `TaskFactory(project, prefix = "Task ")`:

```terlan
let factory = TaskFactory(project = "alpha");
let batch = FactoryBatch(count = 3, start = 5);
let drafts = batch.make(factory);
let stored = batch.create(factory, TaskSeeds(url = Some(database_url)));
```

`create` explicitly selects a `BatchWriter` provider. Empty batches return an
empty list without calling the writer. Writers define their transaction policy;
the task writer commits all tasks and their outbox events together, rolling the
whole batch back on failure. The original factory and batch values stay unchanged.

`turlo seed` invokes the registered `seed` command.
In the tasks application, with `TERLAN_DATABASE_URL` configured:

```sh
../../bin/turlo seed alpha 3 5
```

This inserts `Task 5`, `Task 6`, and `Task 7` for project `alpha`. The starting
sequence is optional and defaults to 1. Repeated runs insert additional tasks;
sequence numbers control titles, not primary keys. Applications own their seed
script and its arguments. A missing script produces a setup diagnostic.

`make test-factories` checks generation and writer dispatch. `make test-seeds`
checks the CLI without storage. `make test-db` verifies successful seeding and
rollback when a later row in a batch fails. It also checks the maximum
factory size of 1000 tasks and their outbox events.

---

Previous · [Test fixtures](fixtures.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Request diagnostics](diagnostics.md)
