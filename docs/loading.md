[Documentation](REFERENCE.md) / Relationships and writes

# Loading relationships

## Count related rows

For just the count per warehouse, select a projection and compare its depot
with the values of the product warehouse column.

```terlan
let stock = Product.field_warehouse().values([Product.by_quantity(5)]);
warehouses.query().select_count(Warehouse.column_label(), Warehouse.field_depot(), stock)
```

This returns one pair per warehouse such as `{"Central", 2}`, including a
zero count when no product qualifies. Duplicate values count separately.
It runs one statement and materializes all matching outer projections.

If you only need to know whether a link matches, use a relationship
predicate. For example, count products with a backup depot named Annex.

```terlan
products.query().filter(Product.has_backup([Warehouse.by_label("Annex")])).count()
```

`Product.without_backup()` selects products with no backup. Pass a filter
list to select products without a *matching* backup, including those with
no backup at all. These predicates compile to scoped `EXISTS` and
`NOT EXISTS` subqueries. They compose with `and_where` and `or_where`,
and the related records stay in the database.

Select just the links a page needs. For example, load backup warehouses
for products with five units in stock.

```terlan
let links = [Product.backup_link()];
products.query().filter(Product.by_quantity(5)).include(links).fetch(page)
```

For records already in memory, use `products.load_links(rows, links)`.
Each result keeps the original record and one optional field per declared
relationship. Use `item.loaded(Product.backup_link())` to check whether
the link was requested. A requested but missing backup yields `true` and
`item.backup == None`. An unrequested backup yields `false` and the same
empty value. Repeating a selector never repeats its batch query. Passing
`[]` skips all relationship reads.

Pass target filters to a selector to constrain the related rows while keeping
the same parent page. For example, load the primary warehouse only if it is
Central and the backup only if it is Annex.

```terlan
let primary = Product.warehouse_link([Warehouse.by_label("Central")]);
let backup = Product.backup_link([Warehouse.by_label("Annex")]);
products.query().include([primary, backup]).fetch(page)
```

An excluded warehouse yields `None`. The link is still marked as loaded.
Repeating a selector combines its filters with AND. To allow alternatives,
use `or_where` within a single selector. Turlo binds these values in the
warehouse batch query. For one relationship, the same filters work with
`with_warehouse(filters).fetch(page)` or `products.load_warehouse(rows, filters)`.

## Load only missing relationships

Start with a record already in memory. The constructor performs no reads.

```terlan
import inventory.Product.ProductRelations.

let item = ProductRelations(record);
item.load_missing(products, [Product.warehouse_link()])
```

For records returned by `include`, `load_links` or a nested inverse loader,
pass the existing relationship snapshots directly to the mapper.

```terlan
let primary = Product.warehouse_link();
let backup = Product.backup_link([Warehouse.by_label("Annex")]);
products.load_missing(items, [primary, backup])
```

The result contains new snapshots in input order. Each link gets one
batch containing only records that still need it. An empty batch, a
fully loaded link or a link with only absent foreign keys skips SQL.
Repeated parents keep their own loaded state, even when two snapshots
of the same record used different filters.

An earlier lookup that found no target or excluded it with a filter
counts as loaded. A later filter applies only to unresolved slots.
Reading `item.record` returns the original record without relationship or
aggregate data. This works for both relationship snapshots and measured rows.
Use `products.load_links([item.record], [primary])` to replace the link
selection while keeping the original parent snapshot.

## Serialize loaded relationships

Choose which links a response may include independently of which links
the query loaded. For example, a product page can load both warehouses
for a policy check and expose only the backup.

```terlan
item.relations_json(include_backup = true)
```

The result has two fields. `data` contains `Product.public_json(item.record)`.
`relations` contains the selected, loaded links. A loaded backup uses
`Warehouse.public_json`. An absent or filtered-out backup becomes JSON
`null`. An unloaded backup is omitted. Calling `item.relations_json()`
leaves `relations` empty even if the query loaded every link.

This separation keeps a public foreign key such as `data.product` intact
when `relations.product` contains the related object. Serialization runs
no queries and follows one level of links. The generator emits selectors
only for mapped belongs-to targets with a public projection, and only
when the owner has a public projection too.

Use `Product.relations_schema(include_backup = true)` to document the
same selection in OpenAPI. The selected property is optional and nullable.
The [inventory test](../examples/inventory/scripts/VerifyRelations.terls)
checks both the response and the SQL query count.

## Serialize a nested public path

For a specification page, select the product and its warehouse once.
Use that selection for both the response objects and their OpenAPI schema.

```terlan
let view = Specification.public_product_path().through(Product.public_warehouse_path());
let item_schema = view.schema();
specs.load_public(rows, view)
```

Here `specs` is the scoped specification mapper and `rows` contains
specification records. The result is a `Result[List[Json], Error]`.
Each object keeps the public specification in `data`. Its
`relations.product` holds the product's public `data` and
`relations.warehouse`. The final warehouse uses its public projection
directly. The product key in `data.product` stays intact.

Each selector accepts the target model's filters. For example,
`Product.public_warehouse_path([Warehouse.by_label("Central")])`
leaves the product visible and puts JSON `null` in its warehouse slot
when the warehouse fails the filter. A filtered product makes the entire
product slot null. Every selected slot is required and nullable in the
schema. Other links stay out of the response.

Turlo generates these selectors only when both sides expose public
fields. Compose longer paths from the inside out. The mapper loads each
populated step in one batch, preserves duplicates and skips empty branches.
Encoding and schema generation issue no queries.

## Serialize public child collections

Start with warehouse records and return the products in each warehouse.
Use `each` to include a second collection on every product.

```terlan
let products = Product.public_children_via_warehouse();
let view = products.each(Specification.public_children_via_product());
let item_schema = view.schema();
warehouses.load_public(rows, view)
```

The child mapper declares the foreign key, so it also supplies the inverse
selector. The mapped child table name becomes the collection key. Here
`relations.products` contains product objects, each with its own
`data` and `relations.specifications`. Using `products` alone yields an
array of public product fields directly. To follow a single link for each
product, use `products.each(Product.public_backup_path())`.

The schema requires an array for each collection. An empty warehouse or
one with no matching products returns `[]`. Child filters such as
`Product.public_children_via_warehouse([Product.by_code("cup")])` preserve
the parent. Children appear in ascending key order. All parent groups
share a batch per populated step. Use a bounded set of parents because
the loader materializes all matching children.

The mapper scopes the related reads. It projects the root records you
supply, so authorize those records before calling `load_public`.

## Select sibling relationships

Use `alongside` to return several links from the same model. Each branch
can have its own filters and nested selection.

```terlan
let details = Product.public_warehouse_path()
    .alongside(Product.public_backup_path())
    .alongside(Specification.public_children_via_product());
let view = Product.public_children_via_warehouse().each(details);
let item_schema = view.schema();
warehouses.load_public(rows, view)
```

Each product has one `data` object and three entries in `relations`.
The warehouse and backup slots can be null. The specifications slot
always contains an array. With products and both warehouse keys present,
Turlo reads the products once and runs one batch for each sibling. The
same `details` works directly with `products.load_public(rows, details)`
for product records, or inside `Specification.public_product_path().through(details)`.

Select each response key once per parent. For example, both
`Product.public_children_via_warehouse()` and
`Product.public_children_via_backup()` would write `products`.
If siblings compete for a key, `load_public` returns an error with code
`DuplicatePublicLink` before reading any relationships. The invalid
selection's `schema()` returns the JSON Schema value `false`.

## Refresh a loaded record

```terlan
item.refresh(products)
```

This reloads the parent by scoped key and repeats only the original
relationship selections with their filters. A previously missing target
can become visible. Multiple filters on the same link still apply together.
The result is `Ok(Some(fresh))` on success or `Ok(None)` for a missing or
out-of-scope parent. The old snapshot remains available. Use
`products.reload(item.record)` to read just the parent.

## Filter by related rows

Given a loaded warehouse record, match products that use it as either their
primary or backup location. The mapping selects the foreign key and the
record supplies the scope and local key.

```terlan
let primary = Product.belongs_to_warehouse(place);
let backup = Product.belongs_to_backup(place);
products.query().filter(primary.or_where(backup)).get()
```

Each branch checks the parent scope independently. A missing backup never
matches. These predicates use the record's identity without reloading it.
For a tagged subject, use `Annotation.belongs_to_subject(subject)`. A
`ProductSubject` and a `WarehouseSubject` with the same local key select
different annotations.

Find warehouses with at least two products in stock. The child selection
inherits the parent scope and runs inside the same SQL statement.

```terlan
let stocked = Product.field_warehouse().values([Product.field_quantity().greater_than(0)]);
let products = Warehouse.field_depot().matches_in(stocked);
warehouses.query().filter(products.at_least(2)).fetch(page)
```

`matches_in` checks the scope and value types. Each matching row contributes
one, including duplicate keys. SQL NULL never matches. Use `any()` or
`none()` to test existence, or compare the count with `equal_to`,
`not_equal_to`, `at_least`, `at_most`, `greater_than` or `less_than`.
Turlo uses `EXISTS` or `NOT EXISTS` when only the presence of a match
matters. Other thresholds use a bound integer.

Sometimes one condition applies to the entire scope. For example, list
products only if their tenant has a warehouse called Annex.

```terlan
let annex = Warehouse.field_depot().values([Warehouse.by_label("Annex")]);
products.query().filter(Product.where_exists(annex)).get()
```

Use `Product.where_not_exists(annex)` for the inverse. Any selected row
counts, even if its projected value is SQL NULL. To require each product's
backup to be Annex, use `Product.field_backup().matches_in(annex).any()`.

For a declared forward link, pass typed filters to its generated
`has_` or `without_` function. The placement of an absence test matters.

```terlan
let no_backup_path = Reservation.without_product([Product.has_backup()]);
let product_without_backup = Reservation.has_product([Product.without_backup()]);
```

The first condition includes reservations with no product. The second
requires an existing product with no backup. Combine either predicate
with `and_where` or `or_where`. A count comparison can also go inside
the link, for example to select reservations whose product is reserved
at least twice.

```terlan
let references = Reservation.field_product().values();
let popular = Product.field_code().matches_in(references).at_least(2);
reservations.query().filter(Reservation.has_product([popular])).fetch(page)
```

## Compare several fields on the same row

Find products with more units than another product in the same warehouse.

```terlan
import turlo.orm.Joins.GreaterThan.

let warehouse = Product.field_warehouse();
let quantity = Product.field_quantity();
let lower = warehouse.against(warehouse)
    .and_on(quantity.against(quantity, GreaterThan))
    .matching();
products.query().filter(lower.any()).get()
```

The receiver is the outer product. Both comparisons must hold for a single
candidate product in the same scope. A smaller quantity in a different
warehouse cannot satisfy this query. Use `lower.at_least(2)` to require two
such products. To restrict candidates, pass their filters to `matching`,
for example `matching([Product.by_code("a")])`.

The inner model can differ from the outer one. Each pair of fields must
share a value type, and all comparisons must use the same two models.
The default comparison is `Equal`. The other choices from `turlo.orm.Joins`
are `NotEqual`, `LessThan`, `AtMost`, `GreaterThan` and `AtLeast`.
SQL NULL fails every comparison, including `NotEqual`.

For a single comparison against an existing selection, pass the operator
directly to `matches_in`.

```terlan
let baseline = quantity.values([Product.by_code("a")]);
products.query().filter(quantity.matches_in(baseline, GreaterThan).any()).get()
```

## Load all links or their inverse

Use `include_all()` to fetch every declared link together.

```terlan
products.query().filter(Product.by_quantity(5)).include_all().fetch(page)
```

The result contains a `ProductRelations` value per product with fields
`record`, `warehouse` and `backup`. Both links share one parent page.
Turlo reads each populated link once, even when several products refer to
the same warehouse. Empty pages and all-null links skip their related reads.

To load the inverse direction, call `products.for_warehouse(keys)` or
`products.for_backup(keys)` with a list of `WarehouseKey` values such as
`{tenant: "gamma", depot: "main"}`. Each method
returns one list of products per key, ordered by product code. Repeating a key
repeats its group. Missing and out-of-scope keys return empty groups. A
nonempty batch takes one statement and loads all matches, so limit the parent
set when the number of products can be large.

An optional second argument filters products before grouping. Use the
corresponding count method when you only need group sizes.

```terlan
let keys = [{tenant: "gamma", depot: "main"}, {tenant: "gamma", depot: "west"}];
products.count_for_warehouse(keys, [Product.by_quantity(5)])
```

The inventory fixture returns `Ok([2, 1])`. Each count belongs to the key
at the same input position. Missing or out-of-scope keys yield zero.
`for_warehouse(keys, filters)` loads the matching records instead.
Both methods skip SQL for empty input.

To load each warehouse's products and their backup warehouses, apply
`include` before the inverse lookup. This example keeps five-unit products
and loads only backups named Annex.

```terlan
let backup = Product.backup_link([Warehouse.by_label("Annex")]);
products.query().filter(Product.by_quantity(5))
    .include([backup]).load_for_warehouse(keys)
```

The first query loads the ordered product groups. Turlo batches each
selected link across **all** groups, so this example needs at most two
statements regardless of how many keys you supply. Empty groups retain
their positions. Duplicate keys repeat their group. Use `include_all()`
for every declared link. These inverse reads materialize all matches, so
bound the key list and filter the products before loading large collections.

---

Previous · [Defining relationships](relationships.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Polymorphic and nested relationships](polymorphism.md)
