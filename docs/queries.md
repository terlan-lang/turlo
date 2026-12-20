[Documentation](REFERENCE.md) / Querying data

# Scoped queries and filtering

## Reuse a scoped query

Take the existing selection as a function argument. Return a typed
predicate when several queries need the same group of alternatives.

```terlan
stored_at(depot: String): ProductFilter ->
    Product.by_warehouse(depot).or_where(Product.by_backup(Some(depot))).

available_at(query: ProductQuery, depot: String, search: String = ""): ProductQuery ->
    let stocked = query.filter(Product.field_quantity().greater_than(0)).filter(stored_at(depot));
    if { search == "" -> stocked; _ -> stocked.filter(Product.contains_code(search, insensitive = true)) }.
```

Start from the authorized mapper. The original query remains available
for a second selection.

```terlan
let base = Product.bind(pool, editor.project).query().filter(Product.by_description(None));
available_at(base, "west", search).order_by_quantity(descending = true).fetch(page)
```

The project, description and stock checks apply to both warehouse alternatives. An empty
search adds no parameter. The function returns a selection, so the caller
can page, count, update or delete the same set. Keep these functions in
application code. The [inventory checks](../examples/inventory/scripts/VerifyScopes.terls)
exercise nested alternatives, query reuse and scoped writes.

## Page through products and load their warehouses

Both read-only and writable mappers expose a query builder. Use a validated
`Page` from [Pagination](../src/turlo/orm/Pagination.terl). The selection defaults
to ascending key order. Import `ProductDescending` from `inventory.Product`
to reverse it.

```terlan
let products = Product.bind(pool, editor.project);
products.query().filter(Product.by_quantity(5))
    .order_by(ProductDescending).with_warehouse().fetch(page)
```

Each `filter` adds a condition and leaves the original selection unchanged.
Combine generated predicates with `and_where` and `or_where` to choose the
grouping. Both sides must belong to the same model. For example, this query
selects products with no description that either have quantity five or use
the west warehouse.

```terlan
let matches = Product.by_quantity(5).or_where(Product.by_warehouse("west"));
products.query().filter(matches.and_where(Product.by_description(None))).fetch(page)
```

The project constraint and every previous `filter` apply to the whole group.
The builder binds values left to right. A cursor boundary applies after all
groups, including when an alternative matches a row before the cursor.

### Resolve a filter on the bound session

Use `filter_on` when a reusable rule depends on the selection's project
or database session. For example, keep a reserve in the wholesale project.

```terlan
let stocked = products.query().filter_on((_target, project) ->
    let reserve = if { project == "wholesale" -> 5; _ -> 0 };
    Product.field_quantity().greater_than(reserve));
stocked.fetch(page)
```

The first argument is the bound PostgreSQL pool or transaction connection.
The second is the typed scope. Return a filter for the same model. An
`or_where` inside the callback stays grouped under the existing filters.
[Locking selections](../examples/inventory/scripts/VerifyLocks.terls) pass
their transaction to the same callback.

Turlo calls the function whenever it renders SQL, including `statement()`
and each reuse of a query. Keep it free of side effects. A database read
inside the function adds a round trip each time. Prefer a typed subquery
when the database can evaluate the rule in the same statement.

Use a typed column to compare a literal, a variable, another field on the
same row or a scalar subquery.
The [PostgreSQL example](../examples/inventory/scripts/VerifySubqueries.terls)
filters available products before ordering and pagination.

```terlan
let quantity = Product.field_quantity();
let available = quantity.greater_than(0);
products.query()
    .filter(available)
    .filter(Product.contains_warehouse("west"))
    .order_by_quantity(descending = true)
    .fetch(page)
```

The methods are `equal_to`, `not_equal_to`, `greater_than`, `at_least`,
`less_than` and `at_most`. Compose an inclusive range with
`quantity.at_least(low).and_where(quantity.at_most(high))`.
The [operand trait](../src/turlo/orm/Subqueries.terl) checks the underlying value
type and, for subqueries, the scope type. Values occupy SQL parameter slots
when the query executes. Ordinary comparisons exclude SQL NULL, including
`not_equal_to`. Use `Product.by_description(None)` to match SQL NULL.

To find products whose backup warehouse matches their primary warehouse,
pass the other column directly.

```terlan
let warehouse = Product.field_warehouse();
let backup = Product.field_backup();
products.query().filter(warehouse.equal_to(backup)).fetch(page)
```

Both fields must belong to the same model and share their underlying value
type. A missing backup fails the equality check. Use `backup.is_distinct_from(warehouse)`
to include missing backups when looking for differences. The generated SQL
uses the mapped column names and consumes no parameter for either column.
Use a join or a scoped subquery to read a different model.

When upgrading an existing application, regenerate its mappers with the
matching Turlo templates. The `ScalarOperand` trait now takes a fourth type
argument for the model. Direct implementations need that argument too.

To select products in a set of warehouses, pass a typed list or the result
of another field's `values()` to the same method. This example also excludes
products with no description and includes both quantity boundaries.

```terlan
let quantity = Product.field_quantity();
let requested = Product.field_warehouse().in_set(["main", "west"]);
let range = quantity.at_least(1).and_where(quantity.at_most(5));
products.query()
    .filter(requested)
    .filter(range)
    .filter(Product.field_description().is_not_null())
    .fetch(page)
```

The [set operand](../src/turlo/orm/Subqueries.terl) binds the entire list to one
parameter. Use `List[String]()` for an empty list of warehouse codes.
`in_set` then matches nothing and `not_in_set` matches every row in scope,
including rows with an absent value. Duplicate entries never duplicate rows.

Use `is_null()` and `is_not_null()` for SQL absence and presence. A stored
JSON null counts as present. Use `is_distinct_from(value)` to include missing
values when excluding a particular value. Its inverse,
`is_not_distinct_from(value)`, also matches two SQL NULLs when a scalar
subquery yields no value.

### Compare mapped scalar values

Use the same comparison methods for literal values and compatible
fields on the same row. The filter keeps the original model and its scope.

```terlan
let reading = Measurement.field_reading();
let weight = Measurement.field_weight();
measurements.query()
    .filter(reading.less_than(weight))
    .filter(weight.in_set([0.75, 2.25]))
    .select(Measurement.column_code())
```

| PostgreSQL mapping | Operand | Comparison behavior |
| --- | --- | --- |
| Small, regular and large integers | `Int` | Supports integer calculations and typed sets. |
| Text and varchar | `String` | Uses database text ordering. Literal substring and pattern methods are available. |
| Boolean | `Bool` | Supports typed literals, same-row comparisons and lists. |
| JSON and JSONB | `Json` | Uses JSONB semantics. Stored JSON null differs from SQL NULL. |
| Enum | `String` | Field expressions compare the label as text. |
| Timestamp with time zone | `String` | Field expressions compare normalized UTC text. Use time filters for instants, local dates and time zones. |
| Decimal | `Numeric` | Compares exact values in PostgreSQL, including values with different scales. |
| Real and double precision | `Float` | Lists for real columns use single precision before comparison. |

Each scalar field supports equality, inequality, ordering, SQL NULL tests,
null-safe comparisons and typed lists. Calculated expressions accept
`in_set` and `not_in_set` too. For example,
`Product.field_quantity().plus(1).in_set([5, 10])` selects quantities
of four or nine. A compatible scoped `values()` selection can replace
the list. Private codecs and vector mappings use separate APIs.

Use `Product.by_description(None)` for SQL NULL or pass `Some(value)` for
equality. `Product.contains_description("50%")` finds that literal text
and skips nulls. The generator emits substring filters only for text.
Pass `insensitive = true` to apply PostgreSQL `lower` to both the column and
the bound search text. The database collation determines case conversion.

For a wildcard search, use a generated string column. This selection finds
descriptions starting with “red” in any case, excluding codes that begin
with the literal prefix `OLD_`.

```terlan
import turlo.orm.Patterns.
import turlo.orm.Patterns.IgnoreCase.

let red = Product.field_description().like("red%", IgnoreCase);
let active = Product.field_code().not_like(Patterns.literal("OLD_") + "%");
products.query().filter(red.and_where(active)).fetch(page)
```

Both methods match the whole value. `%` matches any sequence, `_` one
character and backslash escapes the next character. Use `Patterns.literal`
on user text before appending wildcards. Case-sensitive matching is the
default. `IgnoreCase` uses PostgreSQL `ILIKE`. SQL NULL satisfies neither
predicate. To include missing descriptions, add
`.or_where(Product.by_description(None))` to the description predicate.
All patterns use bound parameters. See the [PostgreSQL checks](../examples/inventory/scripts/VerifyPatterns.terls).

Calling `fetch` issues SQL and returns a counted page of loaded
records or a storage error. The rows and total come from the same statement,
even when the offset is beyond the last row. Separate calls can observe
changes between pages.

Use `fetch_versioned` when a page must share a snapshot with an integer
revision. The [stock loader](../tests/stock/Catalog.terl) uses the member's
project grant as its revision source. Both queries use the same member scope.

```terlan
let grant = StockGrant.field_revision().values([
    StockGrant.by_project(project), StockGrant.by_permitted(true)
]);
StockItem.bind(pool, member).query()
    .filter(StockItem.by_permitted(true))
    .filter(StockItem.field_quantity().greater_than(0))
    .filter(StockItem.contains_title(search, insensitive = true))
    .order_by_quantity(descending = true)
    .fetch_versioned(page, grant.maximum())
```

The scalar reads at most one revision. A missing grant or SQL NULL gives
`Ok(None)`. An authorized empty page gives `Ok(Some({revision, []}))`.
Database and decoding errors return `Err(error)`. The application decides
which predicate grants access and must advance the revision in the same
transaction as changes to the selection. For a fixed two-row first page,
use `Pagination(default_size = 2).page()`. Pass a one-based number to
`page(number)` for later windows. Invalid sizes and offsets return the
same errors as request pagination.

For a list that only needs to know whether another page exists, use
`simple(page)`. It returns `data`, `page`, `per_page` and `has_more`. The
query reads at most one extra row and omits the total count.

```terlan
products.query()
    .order_by_quantity()
    .order_by_warehouse(descending = true)
    .simple(page)
```

Sort methods use selected scalar fields under their application names.
They do not accept raw column strings. Calling a field's method again moves
it to the end with the latest direction. PostgreSQL orders nulls last for
ascending order and first for descending order. The unique key breaks ties,
ascending by default. Use `order_by(ProductDescending)` for descending keys.
Both counted and simple pages use the same ordering. An integer cursor
supports key ordering alone and rejects additional sort columns.

---

Previous · [Typed SQL and schema verification](sql.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Ordering and search](ordering.md)
