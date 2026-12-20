[Documentation](REFERENCE.md) / Querying data

# Calculated fields and SQL expressions

## Calculate values per row

Build an integer calculation once and use it in a filter, projection or
ranking. For example, subtract reserved stock before converting the
remaining cases into individual units.

```terlan
let units = Product.field_quantity().minus(reserved).times(units_per_case);
let available = products.query().filter(units.greater_than(0));
available.select(Product.column_code(), units)
```

The result pairs each product code with an optional integer. PostgreSQL
evaluates operations in the order written. The receivers `plus`, `minus`,
`times`, `divided_by` and `remainder` each accept an integer, a same-model integer column, a scoped integer subquery
or another calculation. Values are bound separately on each use. A missing
scalar or SQL NULL propagates as `None`. Signed 64-bit overflow returns a
database error.

Use `available.order_by(units, descending = true).keyset(25)` to fetch
records in calculated order. Existing sort fields and the local key break
ties. Changing an operand invalidates a cursor created by the earlier
calculation. The [inventory checks](../examples/inventory/scripts/VerifyCalculations.terls)
cover both directions and a borrowed transaction.

## Normalize text in a scoped query

Use the same calculated label to filter products and select its text and
character count in one query.

```terlan
let label = Product.field_description().coalesce("Unlisted").trim().lowercase();
products.query().filter(label.length().greater_than(0))
    .select(Product.column_code(), label.and_select(label.length())).
```

The result pairs each product code with `{Option[String], Option[Int]}`.
The fallback applies only to SQL NULL. A description containing only spaces
becomes empty text and the filter excludes it. Without a fallback, SQL NULL
stays absent through every operation.

| Receiver | PostgreSQL behavior |
| --- | --- |
| `trim()` | Removes ordinary spaces at both ends using `BTRIM`. Tabs and newlines remain. |
| `lowercase()`, `uppercase()` | Convert case according to the database collation. |
| `length()` | Counts characters using `CHAR_LENGTH`. A multibyte character such as `é` counts once. |

These receivers work on mapped text fields and text expressions, including
scoped scalar lookups. Use `products.query().order_by(label).keyset(25)`
to page through normalized labels. The `CalculatedRank` trait keeps cursor
comparisons numeric for integer expressions and textual for string expressions.
Changing the normalization or its bound fallback invalidates the cursor.
Regenerate existing mappers to use the new column receivers and text ordering.

The [grouped example](../examples/inventory/scripts/VerifyGroupedCalculations.terls)
uses `label.length().total()` to sum character counts per warehouse.

## Call a PostgreSQL text function in a scoped query

Use `TextFunction` for a database function that has no dedicated mapper
method. For example, remove leading padding characters and compare product
codes in reverse order. Both operations run on the mapper's connection.

```terlan
import turlo.orm.Subqueries.TextFunction.

when {
    Ok(strip) <- TextFunction("ltrim");
    Ok(reverse) <- TextFunction("reverse")
} else { Err(reason) -> Err(reason) };
let key = Product.field_code().apply_text_with(strip, "0-").apply_text(reverse);
products.query().filter(key.equal_to(search)).select(Product.column_code(), key).
```

The application chooses the function. Keep names in trusted code. Use
`TextFunction("normalize_code", schema = "inventory")` for a function
installed by your migrations. The default schema is `pg_catalog`. Each
identifier must start with a lower-case ASCII letter and contain only
lower-case ASCII letters, digits and underscores, up to 63 bytes.
Invalid names return `InvalidSchema`. The constructor checks spelling only.
PostgreSQL resolves the function and permissions when the query runs.

`apply_text` passes the field as one text argument. `apply_text_with`
adds a bound string, a text expression on the same model or a scoped
text scalar. The result is cast to text. A SQL NULL result becomes
`None`. The function determines what happens to NULL inputs.
Choose deterministic scalar functions for cursor ordering.

The [calculation checks](../examples/inventory/scripts/VerifyCalculations.terls)
use the same expression in an OR filter, a projection, cursor pages and
grouped `HAVING` and ordering. They also call a transaction-local function
against an uncommitted edit. Regenerate existing mappers for these receivers.

## Call a PostgreSQL integer function in a scoped query

To split both available stock and a shipment into equal batches, take
their greatest common divisor. The application supplies the shipment
quantity and chooses the function. The mapper binds the quantity and
keeps the query in the current project.

```terlan
import turlo.orm.Subqueries.IntegerFunction.

when { Ok(gcd) <- IntegerFunction("gcd") } else { Err(reason) -> Err(reason) };
let batch = Product.field_quantity().apply_integer_with(gcd, shipment);
products.query().filter(batch.greater_than(1)).select(Product.column_code(), batch).
```

Use `apply_integer` for one argument, for example
`Product.field_quantity().minus(target).apply_integer(absolute)` with
`IntegerFunction("abs")`. The second argument to `apply_integer_with`
can be an integer, an integer expression on the same model or a scoped
integer scalar. Both receivers cast arguments and results to PostgreSQL
`bigint`. SQL NULL produces `None`. PostgreSQL reports incompatible
signatures and overflow through the query result.

The same trusted name and schema rules as `TextFunction` apply. To call
a function installed by the application, use
`IntegerFunction("pack", schema = "inventory")`. Computed values support
the same filters, projections, ordering and grouped totals as integer
arithmetic. The application can reuse `batch.sum().greater_than(2)` in
`having` and `batch.total()` in the grouped selection.

Run `make test-calculations-db` from the Turlo root to compare the
[typed SQL batch report](../examples/inventory/src/inventory/StockBatches.terl)
with [the same calculation through the ORM](../examples/inventory/scripts/VerifyCalculations.terls)
on PostgreSQL. The standalone report takes its project explicitly. The
ORM gets the project and connection from the bound mapper.

## Mix argument and result types

Declare each PostgreSQL function once. The receiver supplies its first
argument. Here the prefix takes an integer width and the search returns
an integer position.

```terlan
import turlo.orm.Subqueries.{BinaryFunction, SqlText, SqlInteger}.

when {
    Ok(prefix) <- BinaryFunction("left", SqlText(), SqlInteger(), SqlText());
    Ok(position) <- BinaryFunction("strpos", SqlText(), SqlText(), SqlInteger())
} else { Err(reason) -> Err(reason) };
let warehouse = Product.field_warehouse();
let found = warehouse.apply_binary(position, "e");
products.query().filter(found.greater_than(0))
    .select(Product.column_code(), warehouse.apply_binary(prefix, 2)).
```

For one argument use `UnaryFunction("ascii", SqlText(), SqlInteger())`
and `warehouse.apply_unary(initial)` after unpacking the function as `initial`.
Use `SqlBoolean()` for a Boolean result such as `starts_with`. Missing
results decode as `None`, distinct from `Some(false)`.

For three arguments, declare the three input types followed by the result
type. This example starts at the second character and takes a different
number of characters for each product.

```terlan
import turlo.orm.Subqueries.{TernaryFunction, SqlText, SqlInteger}.

when {
    Ok(slice) <- TernaryFunction("substr", SqlText(), SqlInteger(), SqlInteger(), SqlText())
} else { Err(reason) -> Err(reason) };
let piece = Product.field_warehouse().apply_ternary(slice, 2, Product.field_quantity().minus(4));
products.query().filter(piece.equal_to("es")).select(Product.column_code()).
```

`SqlInteger()` and `SqlBigInt()` both accept Terlan `Int`. PostgreSQL
checks the 32-bit or 64-bit cast at execution. Each additional argument may
be a bound value, a compatible expression on this model or a typed
scalar subquery. Use trusted function and schema names. The constructor
validates their spelling and defaults to `pg_catalog`. PostgreSQL resolves
the actual overload and checks casts when the query runs.

Compare [the mapper](../examples/inventory/scripts/VerifyFunctionSignatures.terls)
with the typed SQL reports for [prefixes](../examples/inventory/src/inventory/StockPrefixes.terl)
and [slices and substitutions](../examples/inventory/src/inventory/StockSlices.terl)
using `make test-calculations-db`.

## Extend a scoped query with PostgreSQL syntax

Use the generated model expression for PostgreSQL syntax that a dedicated
mapper method cannot express. For example, `POSITION` takes its arguments
on either side of the keyword `IN`. Import `ProductExpression` from
`inventory.Product` and the SQL types from `turlo.orm.Subqueries`.

```terlan
let position = ProductExpression("position(")
    .arg(SqlText(), search, " in ")
    .arg(SqlText(), Product.field_warehouse(), ")")
    .value(SqlInteger());
products.query().filter(position.greater_than(0))
    .order_by(position).select(Product.column_code(), position).
```

**Only trusted extension code may supply SQL syntax.** The constructor
and each optional suffix are copied into the statement verbatim. Keep
them fixed in source. Never pass request text, identifiers from a form,
or interpolated runtime data in those positions. A fragment must form one
expression, with no statement terminator, manual placeholders or clauses
that change the enclosing query. A subquery written entirely in SQL must
implement its own authorization. Prefer a scoped scalar selection as an
operand so the mapper supplies its scope.

`arg` accepts a bound value, a compatible column or calculation on the
same model, or a scoped scalar subquery. The mapper allocates parameter
positions for each use. It keeps the scope, session, listeners and sort
order of the enclosing query. The compiler checks the operand types and
model. PostgreSQL checks the syntax, casts, grouping rules and permissions
at execution. For offline schema validation of a full statement, use a
[typed SQL report](sql.md#write-a-custom-sql-report).

Use `predicate()` for a Boolean row expression and combine it with
`and_where` or `or_where`. Use `having()` for a Boolean group condition.
A `metric` can appear in the selection and ordering of the same group.
For cursor pagination, `order_by` accepts calculated integer, text, Boolean
and JSON keys. Keep the bound values unchanged across pages. Changing a
value in the sort expression invalidates the cursor.

```terlan
let codes = ProductExpression("string_agg(")
    .arg(SqlText(), Product.field_code(), ", ")
    .arg(SqlText(), separator, " ORDER BY ")
    .arg(SqlText(), Product.field_code(), " DESC)")
    .metric(SqlText());
let stocked = ProductExpression("bool_or(")
    .arg(SqlBigInt(), Product.field_quantity(), " > ")
    .arg(SqlBigInt(), minimum, ")").having();
products.query().group_by(Product.column_warehouse())
    .having(stocked).order_by(codes).select(codes).
```

The [inventory example](../examples/inventory/scripts/VerifyExpressions.terls)
also selects a filtered maximum. A group with no qualifying input keeps
its other metrics and returns `None` for the maximum.

## Apply a PostgreSQL operator

Find products with an odd number of units by testing the low bit of each
quantity. Import `BinaryOperator` and `SqlBigInt` from `turlo.orm.Subqueries`.
With a bound product mapper named `products`, the query is

```terlan
when {
    Ok(mask) <- BinaryOperator("&", SqlBigInt(), SqlBigInt(), SqlBigInt())
} else { Err(reason) -> Err(reason) };
let odd = Product.field_quantity().apply_operator(mask, 1);
products.query().filter(odd.equal_to(1)).select(Product.column_code()).
```

Declare the left, right and result types in that order. For example,
`BinaryOperator("~*", SqlText(), SqlText(), SqlBoolean())` produces a
case-insensitive regular expression test. The right operand can be a bound
value, a compatible expression on this model or a scoped scalar subquery.
Reuse the result in a filter, projection, ordering or grouped calculation.
A SQL null in a projected calculation reads as `None`.

For a prefix operator, import `UnaryOperator` and declare the input and
result types. To rank products by the number of units needed to reach
seven, negate the difference between quantity and seven. Filter out rows
already at or above the target.

```terlan
when {
    Ok(negate) <- UnaryOperator("-", SqlBigInt(), SqlBigInt())
} else { Err(reason) -> Err(reason) };
let shortage = Product.field_quantity().minus(7).apply_operator(negate);
products.query().filter(shortage.greater_than(0)).order_by(shortage)
    .select(Product.column_code(), shortage).
```

Choose the symbol and schema in trusted application code. Turlo validates
their spelling, qualifies the operator with `pg_catalog` by default and
binds literal operands separately. PostgreSQL resolves the overload and
checks the casts when the query runs. The [prefix](../examples/inventory/scripts/VerifyOperators.terls)
and [binary](../examples/inventory/scripts/VerifyFunctionSignatures.terls) examples create custom operators and query them on the same connection.

## Build a function call with a variable number of arguments

Construct a label such as `b:main/6` from a code, a warehouse and the
quantity after a delivery. Reuse the shorter label on packing slips.

```terlan
import turlo.orm.Subqueries.{VariadicFunction, SqlText, SqlBigInt}.

when { Ok(join) <- VariadicFunction("concat", SqlText(), SqlText()) }
else { Err(reason) -> Err(reason) };
let prefix = Product.field_code().call(join)
    .arg(SqlText(), ":")
    .arg(SqlText(), Product.field_warehouse());
let packing = prefix.finish();
let delivery = prefix.arg(SqlText(), "/")
    .arg(SqlBigInt(), Product.field_quantity().plus(1)).finish();
products.query().order_by(delivery).select(Product.column_code(), delivery).
```

`VariadicFunction` takes the function name, first argument type and result
type. Use a trusted name and an optional `schema` (default `pg_catalog`).
Each `arg` checks the value against its SQL type and preserves the original
call. Values can be bound literals, same-model expressions or scoped scalar
queries. `finish()` returns a typed expression without querying PostgreSQL.
The [inventory example](../examples/inventory/scripts/VerifyFunctionSignatures.terls)
also counts non-null inputs with `num_nonnulls` in a grouped filter.

The [packing report](../examples/inventory/src/inventory/StockPacking.terl)
uses the same PostgreSQL functions in a typed SQL template. A missing
backup warehouse disappears from `concat_ws('|', code, backup, quantity)`.
If the backup is itself the separator, `concat_ws(backup, code, quantity)`
returns NULL for that row, so the template declares `alternate: Option[String]`.
The PostgreSQL package checks the separator type and result fields against
the schema snapshot. The bundled Git revision predates these checks.

After ordering by a calculation, use `select` to read mapped fields alone
or pair them with a different calculation. For example, sort by delivery
label and return the shorter packing label.

```terlan
let ordered = products.query().order_by(delivery);
ordered.select(Product.column_code(), packing).
```

Calling `ordered.select(Product.column_code())` returns just the codes.
Both calls materialize all matching rows in rank order. Use
`take_projected` for a bounded set of mapped fields.

PostgreSQL resolves the final argument count and overload at execution.
Use the fixed signatures above when you want Terlan to check the number
of arguments too.

## Split stock into whole cases and loose units

For a case size of three, five units give one full case and two loose
units. Select both values in one scoped query.

```terlan
let units = Product.field_quantity();
let cases = units.divided_by(3);
let loose = units.remainder(3);
products.query().select(Product.column_code(), cases.and_select(loose)).
```

Division truncates toward zero. For a deficit of five units the quotient
is `-1` and the remainder is `-2`. A missing divisor yields `None` for both
expressions. A zero divisor returns a database error.

Use `cases.total()` to sum whole cases packed **per product**. For example,
two products with five units each contribute two cases in total. The
[grouped query](../examples/inventory/scripts/VerifyGroupedCalculations.terls)
also filters warehouses by their loose units using `loose.sum().greater_than(2)`.

## Select calculations without mapped columns

Pass a calculation directly to `select_values` when you only need its result.
For example, find the quantities needed to restock each product to a
target. Import `SqlBigInt` from `turlo.orm.Subqueries`.

```terlan
let shortage = Product.scalar(SqlBigInt(), target).minus(Product.field_quantity());
products.query().filter(shortage.greater_than(0)).order_by(shortage).select_values(shortage).
```

The result is a `Result[List[Option[Int]], Error]`. The generated mapper
binds `target` as a parameter. The query still applies the project scope,
filters and key ordering for ties. An empty scope returns an empty list.

Use `and_select` to return a pair of expressions. Here each matching row
gets the same bound label and its own shortage.

```terlan
let label = Product.scalar(SqlText(), "Restock");
products.query().filter(shortage.greater_than(0)).select_values(label.and_select(shortage)).
```

The [inventory check](../examples/inventory/scripts/VerifyScalarSelections.terls)
also uses a bound string on the left of a PostgreSQL operator. A missing
scalar subquery yields `None`. A bound JSON null yields `Some(value)` with
`value.is_null()` true.

## Select several calculations per row

Use `and_select()` to fetch several calculated or related values alongside
the mapped columns. This query returns the product code, remaining stock
and display label in one round trip.

```terlan
let units = Product.field_quantity().minus(reserved);
let label = Product.field_description().coalesce(Product.field_code());
products.query().select(Product.column_code(), units.and_select(label)).
```

Each row has type `{String, {Option[Int], Option[String]}}`. Each calculation
gets its own null flag. A missing lookup leaves the other values and the
outer row intact. Chain another `and_select()` to pair the existing result
with a third value, or use `units.and_select(label).map(stock)` to decode
the pair into an application record. All expressions must use the same
outer model. The [inventory test](../examples/inventory/scripts/VerifyCalculations.terls)
checks the bindings, query count and transaction visibility.

Mappers generated before multi-column support can keep using their
single-value `ValueSet` and `FirstPer` adapters. Those readers expect the
first scalar column. Reading a subsequent non-null value through one
returns `FixedScalarColumn` to prevent it from decoding the wrong field.

Regenerate to use paired projections or to update the intermediate
generator that passed a two-argument decoder directly to `ValueSet`.
Current mappers bundle the plan and decoder in `ScalarInput`. Run
`turlo model check`, move outdated generated files aside, then run
`turlo model generate` and review the differences before discarding
the originals. The generator refuses to overwrite differing source.

## Supply a fallback for SQL NULL

Use `coalesce` on a mapped field or scalar expression. For example, show a
product code when its description is missing and filter by the same label.

```terlan
let label = Product.field_description().coalesce(Product.field_code());
products.query().filter(label.equal_to(search)).select(Product.column_code(), label)
```

The fallback can be a literal, a field on the same model, a scoped scalar
query or another expression of the same value type. PostgreSQL uses it
only when the first operand is SQL NULL. Empty strings, zero and stored
JSON `null` are present values. A projection still returns an `Option`
because the fallback can also be absent. Chain another `coalesce` to
handle that case.

For example, use the warehouse maximum when available and otherwise
keep each product's own quantity.

```terlan
let quantity = Product.field_quantity();
let peak = quantity.values([Product.by_warehouse("west")]).maximum();
let target = Product.scalar(peak).coalesce(quantity);
products.query().select(Product.column_code(), target.minus(quantity))
```

The query supplies the scope and connection for both operands. An empty
scalar result triggers the fallback. A strict scalar returning several
rows still raises an error when evaluated. The [inventory example](../examples/inventory/scripts/VerifyCalculations.terls)
checks both cases.

## Choose a value with a row filter

Use `when_matching` to keep every row and choose which value it contributes.
For example, count stock above a threshold while keeping warehouses
with no qualifying products in the report.

```terlan
let quantity = Product.field_quantity();
let eligible = quantity.greater_than(5);
let units = quantity.when_matching(eligible, otherwise = 0);
products.query().group_by(Product.column_warehouse()).select(units.total())
```

In the inventory fixture, west contributes six units and main contributes
zero. Applying `filter(eligible)` before grouping would omit main entirely.
Use the same expression in `products.query().select(Product.column_code(), units)`
to inspect each contribution.

The receiver can be a mapped field or a calculated scalar. The predicate
must belong to the same model. The alternative can be a matching literal,
same-model field, calculation or scoped scalar. PostgreSQL evaluates the
alternative when the condition is false or unknown. A matching row whose
chosen value is SQL NULL still yields `None`. Use `coalesce` on the result
to supply a default in that case.

## Average only qualifying values

Omit `otherwise` to return SQL NULL for false or unknown conditions.
Aggregates skip those values. The group still includes every row.

```terlan
let quantity = Product.field_quantity();
let eligible = quantity.greater_than(5);
let chosen = quantity.when_matching(eligible);
let padded = quantity.when_matching(eligible, otherwise = 0);
products.query().group_by(Product.column_warehouse())
    .select(chosen.mean().and_select(padded.mean()))
```

In the [grouped inventory report](../examples/inventory/scripts/VerifyGroupedCalculations.terls),
west has quantities 5 and 6. The first mean is 6 and the second is 3.
Main has two fives, so the results are `None` and `Some(0.0)`. Use
`chosen.non_null_count()` to select the qualifying count alongside the
group's full row count. Use `chosen.count().equal_to(0)` in `having`
to keep only groups without a qualifying value.

## Guard a divisor

Use `null_if` to treat a specific value as absent. For example, reserve
five units and divide by the remaining stock only when it is nonzero.

```terlan
let quantity = Product.field_quantity();
let remaining = quantity.minus(5).null_if(0);
products.query().select(Product.column_code(), quantity.divided_by(remaining))
```

A zero remainder yields `None`. The operand can also be a field or
calculation from the same model, or a scoped scalar query. When the
operand is SQL NULL the original value is preserved. To replace both
empty and absent descriptions, use
`Product.field_description().null_if("").coalesce("missing")`.

## Group calculated values

Call the aggregate methods directly on a calculated integer. This example
subtracts one reserved unit from each row and counts two pieces per
remaining unit.

```terlan
let pieces = Product.field_quantity().minus(1).times(2);
let groups = products.query().filter(Product.field_quantity().at_least(5))
    .group_by(Product.column_warehouse());
groups.having(pieces.sum().at_least(16))
    .order_by(pieces.total(), descending = true)
    .select(pieces.total()).
```

PostgreSQL evaluates the arithmetic per matching row before grouping.
Use `sum()` and `average()` to compare against an `Int` or `Float` threshold.
Use `total()` and `mean()` for ordering and selection. The results are
`Option[Numeric]` and `Option[Float]` respectively. Both ignore null inputs
and return `None` when every input in a group is null. Totals can exceed
the range of an `Int`. Individual row operations still use signed 64-bit
arithmetic and propagate overflow as a database error.
The mapper implements `CalculatedMeasures` for its own expressions, so
another model's totals and thresholds cannot enter this group. Existing
calls using the generated `ProductAggregate` constructor still work.

Counts also work on text and other scalar expressions. To find warehouses
with at least two different labels, give missing descriptions a shared
label before counting them.

```terlan
let label = Product.field_description().coalesce("unknown");
products.query().group_by(Product.column_warehouse())
    .having(label.count_distinct().at_least(2))
    .order_by(label.distinct_count(), descending = true)
    .select(label.distinct_count()).
```

For both mapped columns and calculations, use `count()` and
`count_distinct()` in group conditions. Use `non_null_count()` and
`distinct_count()` for selection and ordering. Both counts ignore nulls
and return an `Int` of zero for an all-null group. In this example a real
description of `"unknown"` and a missing description count as one label.

For integer and text columns or calculations, compare group extrema with
`minimum()` and `maximum()`. Use `lowest()` and `highest()` to select or
order by those values. For example, find warehouses where at least one
product meets a target of six units and show the worst shortfall in each.

```terlan
let margin = Product.field_quantity().minus(6);
products.query().group_by(Product.column_warehouse())
    .having(margin.maximum().at_least(0))
    .order_by(margin.lowest())
    .select(margin.lowest()).
```

The selected margin is an `Option[Int]`. A negative value means that
product fell short of the target. Text extrema return `Option[String]`
using PostgreSQL's collation. Both skip nulls and return `None` if every
input is null. An empty string remains `Some("")`.

Use `and_select()` to fetch several metrics in one database call. For
example, order warehouses by how many different labels they carry and
break ties by the highest adjusted quantity.

```terlan
let labels = Product.field_description().coalesce("unknown").distinct_count();
let peak = Product.field_quantity().plus(1).highest();
let metrics = labels.and_select(peak);
products.query().group_by(Product.column_warehouse())
    .order_by(metrics, descending = true)
    .select(metrics).
```

Each summary keeps its group key and row count. Its `value` is an
`{Int, Option[Int]}` pair. Chaining `a.and_select(b).and_select(c)` gives
`{{a, b}, c}`. Use `metrics.map(report)` to turn a decoded pair into an
application record. Ordering still uses the original expressions from
left to right, with nulls last. To mix directions, order by each metric
separately. All metrics must belong to the same model.

The [grouped calculation tests](../examples/inventory/scripts/VerifyGroupedCalculations.terls)
exercise parameter allocation across clauses in a single scoped query.

---

Previous · [Collections and aggregates](collections.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Subqueries and joins](joins.md)
