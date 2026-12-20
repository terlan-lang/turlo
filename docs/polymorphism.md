[Documentation](REFERENCE.md) / Relationships and writes

# Polymorphic and nested relationships

## Polymorphic subjects

An [annotation](../examples/inventory/db/migrations/20261213000010_annotations.sql)
belongs to either a product or a warehouse. Each target has its own nullable
scoped foreign key. PostgreSQL requires exactly one through
`CHECK (num_nonnulls(product_code, warehouse_code) = 1)`. Declare those
links together with `--belongs-to`. Turlo generates a tagged union when the
constraint covers the declared nullable links. A required owner can
also participate in a polymorphic join.

Choose the subject when creating an annotation. The generated constructor
omits both foreign keys.

```terlan
notes.create_for_product(product.key, AnnotationForProduct("a", "count"))
```

To switch subjects, call `notes.associate_warehouse(note, warehouse.key)`.
The mapper clears the product and sets the warehouse in a single
revision-checked update. Neither branch offers a detach method. PostgreSQL
rejects rows with no subject or multiple subjects.

```terlan
notes.query().fetch_path(page, Annotation.subject_path())
```

This loads the page and one batch per populated branch. Import
`ProductSubject` and `WarehouseSubject` from `inventory.Annotation` and
match each result's `related` field.

```terlan
case item.related {
    Some(ProductSubject(product)) -> product.key.code;
    Some(WarehouseSubject(warehouse)) -> warehouse.value.label;
    None -> "Unavailable"
}
```

For existing annotations use `notes.load_subject(rows)`. A branch filter
such as `for_product = [Product.by_quantity(7)]` affects only that target.
Missing or filtered targets retain a `None` slot. If you already loaded
the links with `include_all()`, call `item.subject()` without another query.
The inverse methods `for_product` and `for_warehouse` follow separate keys
even when the targets share the same code. Adding a target requires a
database migration and regeneration of the mapper.

### Look up and filter subjects

Use `note.value.subject_key()` to identify a subject without loading it.
This returns an optional `AnnotationSubjectKey`. The two variants carry
different scoped keys. A snapshot with no reference or multiple references
returns `None`. To resolve a key directly, use

```terlan
import inventory.Annotation.{ProductSubjectKey, WarehouseSubjectKey}.

notes.find_subject(ProductSubjectKey(product.key))
```

The result contains the same `ProductSubject` or `WarehouseSubject`
variants as `load_subject`. A missing target returns `Ok(None)`. A key
from another project returns `Ok(None)` without SQL.

Use `for_subjects` for one ordered group of annotations per input key.
Each group is ordered by annotation key. Repeated inputs repeat the
group, and missing or out-of-scope keys retain an empty group.

```terlan
let keys = [ProductSubjectKey(product.key), WarehouseSubjectKey(place.key)];
notes.for_subjects(keys, [Annotation.by_message("blue")])
```

`notes.count_for_subjects(keys)` returns one count per slot. Each call
uses one statement for all branches. An empty input skips SQL. To filter
annotations by conditions on the target itself, combine branch predicates.

```terlan
let stocked = Annotation.has_product([Product.by_quantity(7)]);
let north = Annotation.has_warehouse([Warehouse.by_label("North")]);
let matching = stocked.or_where(north);
notes.query([matching, Annotation.by_message("blue")]).select(Annotation.column_code())
```

The message filter applies to both branches. The generated model declares
the available subject types. The bound mapper supplies the project when
the query runs. Reusing `matching` with another project's mapper checks
that project's products and warehouses, even when their local keys match.
See the [scoped subject checks](../examples/inventory/scripts/VerifySubjects.terls).

### Summarize children across subject types

Use one query to count annotations and find their smallest and largest
messages for each product or warehouse.

```terlan
let keys = [ProductSubjectKey(product.key), WarehouseSubjectKey(place.key)];
let report = Annotation.field_message().stats_for_subjects();
notes.load_subject_stats(keys, report)
```

Each result pairs the original tagged key in `record` with its `stats`.
The tag keeps a product and a warehouse with the same local code separate.
Repeated keys repeat the result without increasing counts. Missing and
out-of-scope keys have a zero count and no measures. An empty list skips SQL.

Pass child predicates to `stats_for_subjects([matching])` to restrict the
report. Text fields return the count, existence and extrema. Integer fields
also return the sum and average. Use `.exact()` on an integer report for
totals beyond the range of `Int`. SQL NULL contributes to the child count
and is excluded from the measures. The report uses the mapper's connection
and listeners, including inside a transaction.

### Serialize a loaded subject

Use `loaded.subject_json()` on an annotation with loaded relationships.
For a subject already obtained by pattern matching, call
`Annotation.public_subject(subject)`. The JSON object contains the
branch name in `kind` and the target's declared public fields in `data`.
Unloaded or filtered subjects and branches without a public projection
produce JSON `null`. Serialization never queries the database.

## Polymorphic many-to-many relationships

The [inventory tagging migration](../examples/inventory/db/migrations/20261213000013_tagging.sql)
gives each link a required tag and exactly one product or warehouse.
Each pair has a scoped unique constraint. The generator derives the
subject variants from the declared link names. A product and a warehouse
can share a local code and remain distinct.

```terlan
import inventory.Tagging.
import inventory.Tagging.{ItemSubjectKey, LocationSubjectKey}.

let links = Tagging.bind(pool, project);
let keys = [ItemSubjectKey(product.key), LocationSubjectKey(warehouse.key)];
links.attach(tag.key, keys)
```

For an identity join with exactly the references writable, `attach`,
`detach`, `sync` and `toggle` return the typed keys actually attached and
detached. Each change runs in one statement. Repeated inputs count once.
Keys outside the project fail before SQL. A foreign key error rolls back
the whole change. Use [TaggingSet](relationships.md#serialize-concurrent-link-changes) when
multiple requests can change the same tag's membership.

```terlan
links.subjects_for_tag([red.key, blue.key])
```

This returns one group per tag in link order, using one link query and
one query per populated branch. Pass `for_item` or `for_location` to
filter a branch. For the inverse direction, use

```terlan
links.tag_for_subjects(keys, [Tag.by_label("Red")])
```

The inverse uses at most two queries. Both directions preserve repeated
inputs and empty groups.

### Create records through a polymorphic join

Use the generated constructor for the branch you want to create. For
example, add two new products to an existing tag. Both products inherit
the tag's project. The warehouse `main` must exist in that project.

```terlan
import inventory.Tagging.{TaggingToItem, TaggingToLocation, TaggingToTag, ItemSubjectKey, LocationSubjectKey}.
import inventory.Warehouse.NewWarehouse.
import inventory.Product.NewProduct.
import inventory.Tag.NewTag.
import turlo.database.PostgresSessions.PooledSession.

let storage = PooledSession(pool);
TaggingToItem(storage, tag.key).create_many([
    NewProduct("cup", "main"), NewProduct("mug", "main")
])
```

Use `TaggingToLocation(storage, tag.key).create(NewWarehouse("west", "Annex"))`
for a warehouse. In the reverse direction, the tagged key decides which
foreign key is populated, even if a product and a warehouse share a code.

```terlan
TaggingToTag(storage, ItemSubjectKey(product.key)).create(NewTag("sale", "Sale"))
```

For a warehouse, pass `LocationSubjectKey(warehouse.key)`. Each nonempty
batch uses one target insert and one link insert, plus any queries from
callbacks. The returned records follow draft order. Use `create_with` or
`create_many_with` for a creation listener and `create_prepared` or
`create_many_prepared` for a creation pipeline. A failed insert or callback
rolls back both inserts and callback writes on the same connection. In a
borrowed transaction, earlier work survives. Empty batches skip storage.

These constructors require a writable identity join with exactly the
references writable. Turlo generates a constructor only when the target
mapper also supports creation.

## Start a path from the inverse side

Every mapper can start a path, even when another table holds the foreign
key. Use the join model's `children_via_…` selector to load link records,
then `each` to resolve their targets across the whole batch.

```terlan
let path = Stock.children_via_warehouse([Stock.by_priority(3)])
    .each(Stock.product_path());
Warehouse.bind(pool, project).load_path(sites, path)
```

Each warehouse node has its matching links in `related`. For each link,
`link.record.value.bin` reads the stock bin and `link.related` holds the
optional product. A warehouse with no matching stock has `Some([])`.
The batch takes one stock query and, if there are matches, one product query.

The same traversal works when a link points to one of several target types.

```terlan
let path = Tagging.children_via_tag().each(Tagging.subject_path());
Tag.bind(pool, project).query().fetch_path(page, path)
```

The root query pages tags. One query loads their tagging records, then
one query runs for each populated subject type. Match `link.related` as
`Some(ItemSubject(product))`, `Some(LocationSubject(warehouse))` or `None`.
A filter on `subject_path` keeps the link when it excludes the target.
A filter on `children_via_tag` excludes the link itself.

## Follow one subject branch

To show the warehouse for every tagged product, continue from the item
branch. Turlo generates the selector from the name of the relationship.

```terlan
let stock = Tagging.subject_path().through(Tagging.on_item(Product.warehouse_path()));
let path = Tagging.children_via_tag().each(stock);
Tag.bind(pool, project).query().fetch_path(page, path)
```

For each populated link, `Some(subject)` in `link.related` now holds a node.
Its `record` is the original tagged subject. For an `ItemSubject`,
`subject.related` holds the optional warehouse. A `LocationSubject` keeps
its record and has `None` in that field, even if its key matches a product.
All products share one warehouse lookup. A page without product subjects
skips that lookup.

The branch also accepts collection paths. To fetch the products stored at
each tagged location, use
`Tagging.subject_path().through(Tagging.on_location(Product.children_via_warehouse()))`.
A location with no products yields `Some([])`. The compiler checks that the
path passed to `on_location` starts from a warehouse.

## Forward relationship paths

For a forward chain, compose the generated paths. A reservation can point
to a product, which in turn points to a warehouse.

```terlan
let path = Reservation.product_path().through(Product.warehouse_path());
Reservation.bind(pool, project).query().fetch_path(page, path)
```

The root page costs one statement. Turlo then issues one batch per populated
step for the whole page. Each item has a reservation in `record` and an optional
product node in `related`. The product node has its own `record` and an optional
warehouse record in `related`. A missing product stops that branch and preserves
the reservation. To filter just one step, pass the target model's predicates
to its path, for example `Product.warehouse_path([Warehouse.by_label("North")])`.
The path inherits the originating mapper's scope, handle and query listeners.

Use `reservations.load_path(rows, path)` for records already in memory.
Build longer paths from the inside out with `first.through(second.through(third))`.
Each step must start from the preceding step's target type.

## Extend a loaded relationship

When a page already includes products, use the generated `extend_product`
method to load warehouses in one more query.

```terlan
let reservations = Reservation.bind(pool, project);
let query = reservations.query().include([Reservation.product_link()]);
when { Ok(result) <- query.fetch(page) } else { Err(reason) -> Err(reason) };
reservations.extend_product(result.body().data, Product.warehouse_path())
```

The method accepts relationship snapshots from `include` or `load_links` and
returns the same nested nodes as the corresponding `through` path. It keeps
duplicates in order. A product excluded by an earlier filter stays absent.
If some snapshots never requested products, Turlo loads those products in
one batch first. Foreign parents keep their slot with `related: None`.
When no products remain, Turlo skips the warehouse query.

## Extend a loaded path

When `rows` already contains reservation → product nodes from `load_path`
or a page's `fetch_path` result, continue from the products in memory.

```terlan
import turlo.orm.PathExtensions.PathStep.

let next = Product.warehouse_path().extension();
reservations.extend_path(rows, next)
```

The result has the same shape as loading
`Reservation.product_path().through(Product.warehouse_path())`.
The original records stay in place, including duplicates. A target that
was missing or excluded by an earlier filter stays absent. Only the
warehouse lookup runs.

For deeper paths, describe the layers already in memory from the inside
out. If `rows` contains reservation → product → warehouse nodes, reuse the
product layer and fetch other products at each warehouse in one batch.

```terlan
let children = Product.children_via_warehouse();
reservations.extend_path(rows, Product.loaded_node(children.extension()))
```

Use `per_group()` for an existing list. For example, if `rows` holds
warehouses with their product groups, load each product's reservations.

```terlan
let next = Reservation.children_via_product().per_group();
warehouses.extend_path(rows, next)
```

All groups share the new query. Empty groups stay empty and an entirely
empty batch issues no query. To continue through both stored collections
after this call, use
`Product.loaded_node(Reservation.product_path().per_group()).per_group()`.
The compiler checks the record and collection layers at each step.

Pass authorized snapshots. The mapper reuses their original values, checks
the scope at each stored node and supplies its current connection and
query listeners for new reads. Reload the original path when you need
current values for earlier steps.

## Map warehouse relationships

[Inventory's generated lookup](../examples/inventory/src/inventory/Product.terl)
maps products to scoped warehouse keys. Declare multiple links with
`--belongs-to warehouse=Warehouse,backup=Warehouse`. Each field gets its own
loader and page method. Use `with_backup().fetch(page)` for a
`PageResult[ProductWithBackup]` or `products.load_backup(rows)` for records
already in memory. A null link returns `None` in its original position.
An all-null batch issues no query. The two mappers may name their scope
fields differently. Turlo checks the physical columns of the foreign key
against the target table and primary key, then uses the target mapper's
field names for related keys. The related mapper implements `BatchRelationship`
and inherits the caller's scope and connection. A batch with present keys takes one
query. Each position holds
`Some(record)` or `None` for a missing or foreign key. Repeated keys keep
their positions. Empty input skips the query. A driver or decoding failure
fails the batch.

---

Previous · [Loading relationships](loading.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Inserts and upserts](writes.md)
