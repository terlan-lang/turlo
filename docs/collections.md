[Documentation](REFERENCE.md) / Querying data

# Collections and aggregates

## Read a collection and inspect its SQL

```terlan
let west = products.query().filter(Product.by_warehouse("west")).order_by_quantity(true);
west.find_many(["a", "c", "a", "d"])
```

`find_many` returns each matching local key once, in query order. It skips
missing and inaccessible records. An empty list returns immediately.
`products.find_many(keys)` uses ascending key order. Use local codes only
when they belong to the bound project. Two projects can share a code.

To retain project identity across a batch, import `turlo.orm.Records`
and keep the full keys. For example, given two products with eager links,
read their current records in one query.

```terlan
let keys = Records.keys([north.record, south.record, south.record]);
Records.related_many(keys, products)
```

Each key contains only `project` and `code`. With `products` bound to the
southern project, the northern slot returns `None` even if its code exists
locally. Each matching slot returns `Some(record)`, including repeats.
Neither lookup reloads eager links. A storage failure returns `Err` for
the batch.

Use `west.get()` for all matching records or `west.select(projection)` for
an application-defined result. Both materialize all matches. For a large
result, use keyset windows.

`west.statement()` returns the SQL and ordered parameters for `west.get()`
without contacting PostgreSQL. Treat `params` as sensitive. Query listeners
omit parameter values.

Ranked queries support the same pair of methods. The rank's bindings come
before the filters, after the scope. A union's `statement()` returns
`Result[Statement, Error]` because the branches must share a scope and
database handle. Its `get()` defaults to the first branch's order. Both forms
materialize all matching records only when `get()` runs.

## Order the combined rows of a union

Put a preferred product first across both selections. The first branch's
descending key order breaks ties.

```terlan
let left = rows.filter(Product.by_quantity(5)).order_by(ProductDescending);
let right = rows.filter(Product.by_warehouse("west"));
let combined = left.union_all(right);
let preferred = combined.rank_by([Product.by_code("b")]);
preferred.select(Product.column_code())
```

In the [inventory fixture](../examples/inventory/scripts/VerifyUnions.terls)
the result is `["b", "d", "c", "a", "a"]`. Both branches match `a`.
Use `union` for one copy per scoped key. A list of predicates ranks a
row by its first match. Unmatched rows follow the matches.

Use `combined.order_by(Product.field_quantity(), descending = true)` for a
mapped column, or `combined.order_by(Product.field_code().uppercase())`
for a calculated value. Calling `order_by` or `rank_by` again replaces
the priority. Calling `rank_by([])` restores the first branch's order.
Appending a branch preserves the priority.

The order applies to complete reads, projected values, predicate and
scalar pairs, offset slices, counted pages and simple pages. The mapper
binds the scope once, then the rank, projection and branch operands. It
rejects a different scope or database handle before executing the query.
Run `make test-unions-db` to check both product and profile queries.

## Read the first match or require exactly one

Use `first()` for an ordered choice and `sole()` when a second match
would be an error. Both accept the same typed projection as `select`.
Omit it to load the record with its scoped key and revision.

```terlan
import inventory.Product.
import inventory.Product.ProductMapper.
import std.core.{Error, Option, Result}.
import turlo.orm.Retrieval.SoleError.

highest_stock(products: ProductMapper): Result[Option[String], Error] ->
    products.query().order_by_quantity(descending = true).first(Product.column_code()).

stock_for(products: ProductMapper, code: String): Result[Int, SoleError] ->
    products.query().filter(Product.by_code(code)).sole(Product.column_quantity()).
```

The first query breaks ties by product code and returns `Ok(None)` if
the scope is empty. The second returns `Err(MissingRecord)` for no match
and `Err(MultipleRecords)` for two or more matches, even if the projected
values agree. Import `MissingRecord` from `turlo.orm.Records` and
`MultipleRecords` from `turlo.orm.Retrieval`. Both reads propagate storage
and decoder errors. They use SQL limits of one and two respectively.

For a nullable column, `first(Product.column_description())` returns
`Ok(Some(None))` when the first row has a SQL NULL description.
`Ok(None)` means there was no row.

Projected `first` and `select` also work on `union` and `union_all`.
The first branch sets the default order. For example,
`west.union_all(all).first(Product.column_code())` reads one code with
`LIMIT 1`. Use `select(Product.column_code())` for the ordered list,
including repeated codes from `union_all`.

## Select and count distinct values

Pass a projection to `distinct` to keep the first occurrence of each
value in query order. For example, list each warehouse once, starting
with the one that holds the largest quantity of any single product.

```terlan
import inventory.Product.
import inventory.Product.ProductMapper.
import std.collections.List.
import std.core.{Error, Result}.

warehouses_by_stock(products: ProductMapper): Result[List[String], Error] ->
    products.query().order_by_quantity(descending = true).distinct(Product.column_warehouse()).

warehouse_count(products: ProductMapper): Result[Int, Error] ->
    products.query().count_distinct(Product.column_warehouse()).
```

Both operations run in PostgreSQL within the query's scope and filters.
`count_distinct` skips sorting and decoding. Combine columns with
`and_select` to compare tuples. Repeated columns count once. Uniqueness
is determined before `map`, so two distinct quantities can map to the
same display value.

| Input | `distinct` | `count_distinct` |
| --- | --- | --- |
| No rows | Empty list | 0 |
| One nullable column | Keeps one SQL NULL as `None` if present | Excludes SQL NULL |
| Two or more different columns | Keeps each combination once | Counts each combination, including all-null tuples |

JSON null counts as a value. PostgreSQL compares JSON fields as JSONB.

To find warehouses with matching products, use a scoped membership
filter. Each warehouse qualifies once even when several products match.
The [database checks](../examples/inventory/scripts/VerifyGroups.terls)
exercise this query with duplicate warehouse codes in the product rows.

```terlan
import inventory.{Product, Warehouse}.
import inventory.Warehouse.WarehouseMapper.
import std.collections.List.
import std.core.{Error, Result}.

matching_depots(warehouses: WarehouseMapper, quantity: Int): Result[List[String], Error] ->
    let places = Product.field_warehouse().values([Product.by_quantity(quantity)]);
    warehouses.query().filter(Warehouse.field_depot().in_set(places)).select(Warehouse.column_depot()).
```

## Summarize a selection

For a summary, use the same filtered query without loading the rows.

```terlan
let available = products.query().filter(Product.by_warehouse("main"));
available.sum_quantity()
```

Each summary runs one SQL statement. `count()` returns the matching row
count and `exists()` asks PostgreSQL whether any row matches. Both return
a `Result`, as do the field-specific methods below. Sorting is ignored.

| Method | Successful value |
| --- | --- |
| `sum_quantity()` | Optional integer sum, checked against the signed 64-bit range |
| `avg_quantity()` | Optional floating-point average |
| `min_quantity()`, `max_quantity()` | Optional integer minimum or maximum |
| `min_description()`, `max_description()` | Optional text in database sort order |

Field summaries skip SQL NULL and return `None` when there are no non-null
inputs. Zero and empty text remain `Some(0)` and `Some("")`. The generator
provides sums and averages for integers and extrema for integers and strings.
Enum labels and UTC timestamps use their mapped string expressions.

## Preserve exact integer totals and averages

Use `summarize` when a total might exceed a signed 64-bit integer or
rounding an average would lose information.

```terlan
let quantity = Product.field_quantity();
products.query().summarize(quantity)
```

One statement returns `Ok(Some(summary))` with the count, minimum,
maximum, total and average. No non-null inputs gives `Ok(None)`.
`summary.total()` returns `Ok(Int)` or `Err(SumOverflow)`.
`summary.total_text()` always preserves the complete signed digits.
Conversion takes place after the query, so overflow leaves the
transaction usable.

For a total of 21 over four rows, `summary.average` is
`{whole: 5, remainder: 1, divisor: 4}`. The whole part truncates toward
zero. For a negative total the remainder is negative or zero.
The same operation works with a grouping key.

```terlan
products.query().group_by(Product.column_warehouse())
    .having(quantity.sum().greater_than(100))
    .summarize(quantity)
```

PostgreSQL compares the full sum with the bound threshold. Each group's
`count` includes every row, while the optional summary in `value`
counts only non-null inputs. This API covers mapped integer columns.

## Sum decimal and floating-point columns

PostgreSQL `numeric` and `decimal` map to `turlo.orm.Numerics.Numeric`.
Use decimal text to preserve digits and scale. The constructor checks
the spelling before a query runs.

```terlan
import turlo.orm.Numerics.Numeric.

let all = Measurement.bind(pool, project).query();
when {
    Ok(floor) <- Numeric("10.00");
    Ok(Some(total)) <- all.filter(Measurement.field_amount().greater_than(floor)).sum_amount()
} else { _ -> None };
Some(total.text())
```

PostgreSQL evaluates the comparison and aggregate before converting the
result to text. `avg_amount()` retains PostgreSQL's decimal result, including
its rounding for repeating averages. `Numeric.text()` preserves the returned
scale. Compare numbers with the generated filters. Two spellings such as
`0.875` and `0.8750` can differ as Terlan values while matching in the database.

Pass a list of validated decimals to match several prices with one bound
parameter. The values stay exact through list expansion.

```terlan
when {
    Ok(first) <- Numeric("0.875");
    Ok(second) <- Numeric("9007199254740993.1250")
} else { Err(reason) -> Err(reason) };
let amount = Measurement.field_amount();
all.filter(amount.in_set([first, second])).select(Measurement.column_code())
```

Use `amount.is_distinct_from(first)` to retain rows with missing amounts.
`amount.not_in_set([first])` excludes them under SQL's usual null rules.
The empty exclusion list `List[Numeric]()` keeps every row in scope.

Regenerate numeric mappers when upgrading. Numeric field selectors now
return a model-specific `ScalarField`. Update explicit `Measure` annotations
on these selectors or let Terlan infer the type. Grouped aggregate
comparisons continue to use `Measure`.

`real` and `double precision` map to `Float`. Their sums and averages follow
PostgreSQL floating-point arithmetic. Both families support `min`, `max`,
`sum` and `avg` on scoped queries and groups. A group containing only SQL
NULLs keeps its row count and returns `None` for the aggregate.

Generated HTTP handlers accept decimal strings with an optional minus sign
and fractional part. They return decimal strings and JSON numbers for floating
fields. Nonfinite values are unsupported. These fields support typed literal
filters and projections. They cannot serve as scope or primary keys. See the
[PostgreSQL and HTTP checks](../examples/inventory/scripts/VerifyMeasurements.terls).

## Page through numeric values

Use the generated sort methods on a query or locking selection. For example,
sort by the lowest amount first, then by the highest reading for equal amounts.

```terlan
let ordered = Measurement.bind(pool, project).query()
    .order_by_amount()
    .order_by_reading(descending = true);
ordered.keyset(25)
```

Pass the returned `next` to `ordered.keyset(25, next)` or `previous` to
`ordered.keyset_before(25, previous)`. Keep the scope and sort directions
unchanged. Equal numbers such as `2.0` and `2.00` share a sort position.
The next sort column and finally the record key break ties. SQL NULLs
come last in ascending order and first in descending order.

The [numeric ordering checks](../examples/inventory/scripts/VerifyMeasurementOrder.terls)
exercise direct reads, counted and simple pages, encrypted HTTP cursors
and ordered updates. Decimal cursor values retain their digits.

## Summarize groups

To get stock totals for warehouses that have at least two products,
group by the warehouse column and filter the groups by their row count.

```terlan
products.query().group_by(Product.column_warehouse())
    .having_count_at_least(2).sum_quantity()
```

Each summary contains `key`, `count` and `value`. The count includes
every matching row. A field aggregate skips SQL NULL and returns `None`
when the entire group lacks a value. Use `count()` alone for just
`key` and `count`. No matches yield an empty list.

Use `and_select` to group by multiple columns. A projection's `map`
transforms the returned key after grouping. PostgreSQL compares JSON
keys as JSONB and keeps JSON null separate from SQL NULL. Groups come
back in ascending column order with SQL NULL last. Row filters run
before grouping. The group count threshold runs afterward.

## Select and order grouped expressions

Use the same metric for sorting and selection. This report ranks warehouses
by the exact sum of the selected product quantities. The supplied mapper
provides the project, database connection and query listeners.

```terlan
let quantity = Product.field_quantity();
let total = quantity.total();
products.query()
    .filter(quantity.at_least(minimum).or_where(Product.by_code(exceptional)))
    .group_by(Product.column_warehouse())
    .having(quantity.sum().at_least(threshold))
    .order_by(total, descending = true)
    .select(total)
```

Each result carries the warehouse key, matching row count and optional
exact total. PostgreSQL orders by the numeric sum before converting it to
text for transport. Call `text()` on the returned `Numeric` to preserve
every digit. The [scoped stock report](../examples/inventory/src/inventory/Reports.terl)
uses this path for totals above the signed 64-bit range.

| Metric | Selected value |
| --- | --- |
| `quantity.total()` | `Option[Numeric]` for an integer column |
| `quantity.mean()` | `Option[Float]` for an integer column |
| `field.distinct_count()` | `Int` counting distinct non-null inputs |

Group ordering defaults to ascending. Each `order_by` appends a sort field,
with nulls last and the group keys breaking ties. A group can select one
metric and sort by another. Only metrics from the grouped model are accepted.
The [database checks](../examples/inventory/scripts/VerifyScopedReports.terls)
cover bound alternatives, transaction visibility and the emitted query event.

## Filter groups with typed conditions

Use `filter` for individual rows and `having` for the resulting groups.
This report includes warehouses with at least two in-stock products
and a total of ten or more units. The average is computed over the
same in-stock products.

```terlan
import inventory.Product.
import inventory.Product.ProductMapper.
import std.collections.List.
import std.core.{Error, Option, Result}.
import turlo.orm.Aggregates.Summary.

warehouse_report(products: ProductMapper): Result[List[Summary[String, Option[Float]]], Error] ->
    let quantity = Product.field_quantity();
    products.query()
        .filter(quantity.greater_than(0))
        .group_by(Product.column_warehouse())
        .having(Product.row_count().at_least(2))
        .having(quantity.sum().at_least(10))
        .avg_quantity().
```

| Expression | Comparison value |
| --- | --- |
| `Product.row_count()` | `Int` count of all matching rows |
| `field.count()`, `field.count_distinct()` | `Int` count of non-null values or distinct non-null values |
| `quantity.sum()`, `quantity.average()` | `Int` sum or `Float` average of an integer column |
| `field.minimum()`, `field.maximum()` | The column's `Int` or `String` type |
| `field.group_key()` | The mapped column type before projection transforms |

Use `equal_to`, `not_equal_to`, `less_than`, `at_most`, `greater_than`
or `at_least` with a bound value. Use `is_null()` and `is_not_null()`
to test SQL NULL. A JSON null key matches `equal_to(Json.null())`.
If a `group_key()` column is missing from the projection, execution
returns an error with code `turlo.orm.Having.InvalidGroupKey` before
issuing SQL.

Successive `having` and `or_having` calls combine from left to right.
For explicit parentheses, build a condition first, for example
`low.or_having(high).and_having(active)` means `(low OR high) AND active`.
Both branches stay inside the row filters and authorized scope.
`having_count_at_least` sets an independent minimum that applies to all
branches. A later call replaces that minimum. Use `Product.row_count()`
inside the condition when the count belongs to only one branch.

---

Previous · [Pagination and streaming](pagination.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Calculated fields and SQL expressions](expressions.md)
