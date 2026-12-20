[Documentation](REFERENCE.md) / Querying data

# Subqueries and joins

## Compare columns and subqueries

Use `field_*` to compare mapped columns in a single database request.
For example, find the highest stock level in the project and count the
products at that level stored in warehouses named Annex.

```terlan
let depots = Warehouse.field_depot().values([Warehouse.by_label("Annex")]);
let stock = Product.field_quantity();
products.query()
    .filter(Product.field_warehouse().in_set(depots))
    .filter(stock.equal_to(stock.values().maximum()))
    .count()
```

`values()` selects the field across the outer project's rows. Pass a list
of filters to narrow that selection independently of outer filters.
Each selection inherits the outer connection and project at execution.
Scope keys and underlying field types must match. Optional columns can
be compared with required columns of the same underlying type.

`in_set` and `not_in_set` follow SQL semantics. An empty set matches
nothing with `in_set` and everything with `not_in_set`. A set containing
NULL makes `not_in_set` reject every row. Use `minimum()` or `maximum()`
with any of the six scalar comparisons. Both extrema ignore NULL
and yield NULL for an empty or all-null selection, so no comparison matches.

## Select one scalar value

When the filter identifies at most one row, use `scalar()`. For example,
find products with less stock than a particular item.

```terlan
let quantity = Product.field_quantity();
let benchmark = quantity.values([Product.by_code("mug")]).scalar();
products.query().filter(quantity.less_than(benchmark)).get()
```

An absent row or a selected SQL NULL yields SQL NULL. PostgreSQL reports
a cardinality error if the scalar evaluates to multiple rows, even if they
hold the same value. Use `Product.scalar(benchmark).is_null()` to test for
absence or `Product.scalar(benchmark).greater_than(0)` to compare a scalar
with a literal. The model determines which outer columns can participate.

When several rows qualify, `first_by` chooses one in the requested order.
For example, return the code of the product with the largest quantity.

```terlan
let leader = Product.field_code().first_by(Product.field_quantity(), descending = true);
products.query().select_with(Product.column_code(), leader)
```

Ties use ascending local key. A selected SQL NULL stays NULL. To choose
one product **per warehouse**, correlate the selection with the outer depot.

```terlan
let best = Product.field_code().first_per(
    Product.field_warehouse(), Product.field_quantity(), descending = true);
let leader = Warehouse.field_depot().related(best);
warehouses.query().filter(leader.equal_to("mug")).get()
```

Use the same selection to show the leading product alongside every
warehouse, including warehouses with no matching product.

```terlan
warehouses.query().select_related(Warehouse.column_label(), leader)
```

The result pairs each label with an optional product code. The query
preserves rows with no match and duplicates from `union_all`. The outer
field determines the model that can project or filter by `leader`.

The same `best` works with `order_by_related`. The compiler infers
`FirstPer[Scope, Key, Value]` from the fields. Regenerate models and
add the value type to any explicit two-argument annotations.

## Project a scalar alongside each row

Use `select_with` to return a projection alongside one scalar. For example,
compare each product's quantity with the highest quantity in its project.

```terlan
let stock = Product.column_code().and_select(Product.column_quantity());
let highest = Product.field_quantity().values().maximum();
products.query().select_with(stock, highest)
```

Each result is a pair such as `{{"a", 5}, Some(6)}`. The scalar is shared by
all rows in the same statement. It has its own filters and inherits the
outer scope. An empty or all-null scalar selection returns `None` alongside
each row. A stored JSON null returns `Some(Json.null())`. The method also
works on `union` and `union_all` and preserves their ordering and duplicates.

Combine two filtered selections of the same model with `union`.

```terlan
let low = products.query().filter(Product.by_quantity(1));
let unassigned = products.query().filter(Product.without_backup());
low.union(unassigned).fetch(page)
```

`union` returns each matching model key once. `union_all` preserves
duplicates when a product matches both filters. You can chain either
operation. Each step combines the preceding result with the next query.
The first query supplies the default ordering and listeners. Use
[`rank_by` or `order_by`](collections.md#order-the-combined-rows-of-a-union) to sort the
combined selection. All branches must use
the same project and the same pool or transaction handle.

Use `fetch(page)` for a counted page, `simple(page)` for a page with
lookahead, or `select(Product.column_code())` for all matching codes.
Projection happens after combining records, so two different products
with the same quantity still contribute two values.

Use `with_warehouse()` after filters and ordering to fetch a
`PageResult[ProductWithWarehouse]`. Each item pairs its `record` with an
optional `warehouse`. A populated page takes two statements. The parent
count and rows come first, followed by one warehouse query. An empty
page keeps the total and skips that second query. Use a transaction with
the desired isolation level if the two reads need a common snapshot.
For records already in memory, call `products.load_warehouse(rows)`.

To count and load matching products and warehouses in one statement,
join the declared link. The optional `matching` list accepts warehouse
filters. Product filters and ordering stay on the product query.

```terlan
products.query().filter(Product.by_quantity(5))
    .join_warehouse(page, matching = [Warehouse.by_label("Central")])
```

An inner join drops products without a match before counting and paging.
Use `left_join_backup(page)` to keep every selected product, including
those with no backup. With `left_join_backup(page, matching = filters)`,
an excluded backup also yields `None`. Both forms return the same page
shape as loading the link with `with_backup()`. The mapper binds both
sides to the same project and connection. Each call joins one declared link.

You can also join two mapped fields without declaring a relationship.
For example, start from warehouses and page the products with five units.

```terlan
let stock = Product.field_warehouse().matches([Product.by_quantity(5)]);
warehouses.query().join(page, Warehouse.field_depot(), stock)
```

Each item has a warehouse in `record` and a product in `related` wrapped
in `Some`. Use `left_join` to include warehouses without a matching product
once with `related` set to `None`. The total counts pairs, including those
unmatched rows for a left join. The query orders by the warehouse selection
then product key, so matches for one warehouse can span page boundaries.
Both sides use the same project and connection. The field types must match.
SQL NULL never matches, even when both columns are nullable.

Use `right_join` to keep every filtered product in the target selection.
The returned `related` product is required. Its warehouse in `record` is
`None` when no warehouse matches. Each side filters its rows before the
join, so a filter on warehouses cannot remove an unmatched product.

```terlan
let backups = Product.field_backup().matches([Product.by_quantity(5)]);
warehouses.query().right_join(page, Warehouse.field_depot(), backups)
```

For a Cartesian product, use `warehouses.query().cross_join(page, Product.join_rows())`.
Pass filters to `join_rows` to limit the target rows. A cross join has
no comparison. Its total is the product of the two filtered counts.

For a different comparison, choose an operator from `turlo.orm.Joins`.
The left field comes first. This example pairs each product with every
product that has *more* units in stock.

```terlan
import turlo.orm.Joins.LessThan.

let stock = Product.field_quantity();
products.query().join(page, stock, stock.matches().using(LessThan))
```

The supported comparisons are `Equal` (default), `NotEqual`, `LessThan`,
`AtMost`, `GreaterThan` and `AtLeast`. All require two non-null values.
An outer join can still return an unmatched row with a null comparison field.

Text targets also support `like()` and `not_like()`. For example,
`Warehouse.field_label().matches().like()` treats each warehouse label as
a PostgreSQL pattern for the left field. In the pattern, `%` matches any
sequence and `_` matches one character. Use ordinary equality for literal text.

Use `join_many` when one query needs several targets. To fetch each product
with its required warehouse and optional backup, reuse the same target twice.

```terlan
let depot = Warehouse.field_depot().matches();
let primary = Product.field_warehouse().on(depot);
let backup = Product.field_backup().left_on(depot);
products.query().join_many(page, primary.and_join(backup))
```

Each item contains the product in `record`. Its `related` value is a pair,
for example `{Some(main), None}`. Each `on` requires a match and `left_on`
allows a missing match. Use `Product.cross(Warehouse.join_rows())` to add
every warehouse in the project. Each comparison starts from a mapped field
of the root model. The target can carry its own filters and comparison.

`and_join` preserves the grouping of related values. For example,
`first.and_join(second.and_join(third))` returns `{a, {b, c}}` in `related`.
When two targets each match twice, their root contributes four rows to the
page total. Turlo orders by the root query and then each target key in
declaration order. Repeated tables get independent aliases in one statement.

## Combine conditions in one join

Match a product to a warehouse when either its primary or backup depot
matches. Keep only matches with the Annex label, while preserving products
without a match.

```terlan
let depot = Warehouse.field_depot().join_key();
let primary = Product.field_warehouse().joins(depot);
let backup = Product.field_backup().joins(depot);
let annex = primary.or_on(backup).and_right(Warehouse.by_label("Annex"));
products.query().left_join(page, annex.select(Warehouse.column_label()))
```

The condition is `(primary OR backup) AND label`. A warehouse satisfying
both alternatives appears once for that product. For separate primary and
backup values on the same row, use `join_many` with `and_join`.

| Method | Effect |
| --- | --- |
| `joins(key)` | Compare equal mapped values. Pass a second argument such as `LessThan` to change the comparison. |
| `and_on`, `or_on` | Combine conditions between the same two models. Each side keeps its own parentheses. |
| `and_left`, `or_left` | Include a predicate on the root model in the match. |
| `and_right`, `or_right` | Include a predicate on the target model in the match. |
| `select` | Choose the target projection after composing the condition. Omit it to load the target record. |

Use the completed condition with `join(page, condition)`,
`left_join(page, condition)` or `right_join(page, condition)`. The mapper
binds predicate values after the root filters. Both sources stay in the
authorized scope, including every alternative. An outer join keeps unmatched
rows on its preserved side. A query-level `filter` removes root rows before
matching. Counting and pagination follow the join.

## Project the joined rows

Use `project` on the target's join column to choose the values in
`related`. This page includes every warehouse and the code and quantity
of each in-stock product.

```terlan
let columns = Product.column_code().and_select(Product.column_quantity());
let available = Product.field_quantity().greater_than(0);
let stock = Product.field_warehouse().project(columns, [available]);
warehouses.query().left_join(page, Warehouse.field_depot(), stock)
```

Each match returns `Some({code, quantity})`. An unmatched warehouse
returns `None`. Projecting a nullable description can return
`Some(None)` for a matched product with a SQL NULL description.
Use `columns.map(stock_item)` to turn the pair into an application value.

The target filters rows before the join. It selects the requested fields,
null indicators and the keys needed for matching and stable order.
The outer query supplies the scope and connection. Reuse a target in
`join`, `left_join`, `right_join`, `cross_join` or `join_many`.

Generated columns supply both a driver row decoder and a JSON snapshot
decoder. For a custom `Projection`, supply the snapshot decoder as the
third constructor argument. It receives projected fields and null markers.
Turlo strips the internal join and ordering keys before decoding.
A matched row without that decoder returns
`MissingSnapshotDecoder`. A decoder error fails the page. See the
[projected join tests](../examples/inventory/scripts/VerifyDerived.terls)
for both paths.

## Join a grouped query

To show one stock total per warehouse, group the products by warehouse
before joining them. A warehouse with ten matching products contributes
one row to the page.

```terlan
let stock = Product.field_warehouse().grouped().sum_quantity();
warehouses.query().left_join(page, Warehouse.field_depot(), stock)
```

`grouped()` creates a reusable selection. The warehouse query supplies
the project and connection when it runs. The join, total and page use
one statement. Replace `left_join` with `join` to omit warehouses without
matching products.

Each result contains a warehouse in `record`. The optional `related`
summary carries the group key, matching row count and optional value.
`None` means no group matched. A present group with only SQL NULL inputs
has a positive count and `value == None`. Use `grouped().count()` for
just the key and count. A right or cross join can return a SQL NULL
group key, represented by `None`.

Pass row filters to `grouped` and use `having` to filter whole groups.
Building the target checks that any direct key comparison uses the
grouping column. It returns `Err` with code `InvalidGroupKey` on a mismatch.

```terlan
let available = Product.field_warehouse().grouped([Product.field_quantity().greater_than(0)]);
when { Ok(stores) <- available.having(Product.row_count().at_least(2)) }
else { Err(reason) -> Err(reason) };
warehouses.query().join(page, Warehouse.field_depot(), stores.avg_quantity())
```

Use the standard `on`, `left_on` and `and_join` methods to combine
targets, for example to show a sum and an average on the same page.

## Compare a record with its group

Select products whose quantity exceeds their warehouse average.

```terlan
import turlo.orm.Joins.GreaterThan.

let warehouse = Product.field_warehouse();
let average = warehouse.grouped().avg_quantity();
products.query().join(page, warehouse, average, Product.field_quantity(), GreaterThan)
```

The join matches warehouse keys and compares each product with its group
before pagination. Filtering the outer query leaves the average unchanged.
Pass filters to `grouped` to change which products contribute to the average.
Use `left_join` to keep every product or `right_join` to keep every group.
SQL NULL values never satisfy the comparison.

Choose `Equal`, `NotEqual`, `LessThan`, `AtMost`, `GreaterThan` or `AtLeast`.
Integer columns support counts, sums, averages and integer extrema. String
columns support string extrema. PostgreSQL compares the numeric average
before Turlo decodes it as a `Float`. Mapping an ordinary projection to a
summary returns `MissingGroupOutput` because it supplies no SQL aggregate.

## Combine conditions on a grouped join

To include products above the warehouse average or a featured product,
require at least two products in the warehouse and keep every warehouse
group in the result.

```terlan
import turlo.orm.Joins.{GreaterThan, AtLeast}.

let warehouse = Product.field_warehouse();
let average = warehouse.grouped().avg_quantity();
let eligible = Product.field_quantity().against_group(GreaterThan)
    .or_left(Product.by_code(featured))
    .and_count(AtLeast, 2);
products.query().right_join(page, warehouse, average, eligible)
```

The key comparison applies to the entire condition. The featured product
can match only its own warehouse. A warehouse with one product appears
with `None` in `record`. Moving that count test into `having` would remove
the group before the join.

| Method | Condition inside the join |
| --- | --- |
| `field.against_group(comparison)` | Compare a mapped root field with the group's measure. The default is `Equal`. |
| `and_on(other)`, `or_on(other)` | Combine nested comparisons to the same measure, retaining parentheses. |
| `and_left(filter)`, `or_left(filter)` | Apply a bound predicate from the root model. |
| `and_count(comparison, n)`, `or_count(comparison, n)` | Compare the group's row count with a bound integer. |

The same condition works in `join`, `left_join` and `right_join`. Group
filters and `having` determine which groups exist. The join condition
determines which rows pair with them before counting and pagination.
See the [inventory checks](../examples/inventory/scripts/VerifyGroupMatches.terls).

## Show which rows match a filter

Return every warehouse label and a Boolean indicating whether it holds
a product with more than five units in stock.

```terlan
let stock = Product.field_warehouse().values([Product.field_quantity().greater_than(5)]);
let stocked = Warehouse.field_depot().matches_in(stock).any();
warehouses.query().select_match(Warehouse.column_label(), stocked)
```

The result contains pairs such as `{"Annex", true}` and
`{"Central", false}`. The predicate and projection run in one statement
within the same authorized scope. Use `filter(stocked)` when you want
only matching warehouses.

`select_match` accepts any filter for the outer model. SQL false and
unknown both produce `false`. Existing query filters still restrict the
rows returned. The method preserves ordering and `union_all` duplicates.

---

Previous · [Calculated fields and SQL expressions](expressions.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Defining relationships](relationships.md)
