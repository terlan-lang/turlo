[Documentation](REFERENCE.md) / Querying data

# Ordering and search

## Replace a query's ordering

Use `reorder()` to clear the sort fields and restore ascending key order.
The original query keeps its ordering. Both selections retain the same
filters and project scope.

```terlan
let stocked = products.query().filter(Product.field_quantity().greater_than(0));
let by_stock = stocked.order_by_quantity(descending = true);
let by_warehouse = by_stock.reorder().order_by_warehouse();
by_warehouse.fetch(page)
```

Use `reorder(ProductDescending)` to clear the fields and use descending
keys. In contrast, `order_by(ProductDescending)` changes only the key
tie-breaker. On a locking query, `reorder` preserves the transaction,
lock strength and wait policy.

For the newest delivery use `deliveries.query().order_by_sent_at(true).first()`.
For the oldest use `deliveries.query().order_by_sent_at().first()`.
The generated method names the timestamp explicitly. Equal instants
use the key tie-breaker.

## Shuffle a selection

Call `shuffle()` once to draw a fresh seed. Reuse the returned selection
for counted, simple or keyset pages. To reproduce the order on a later
request, supply the same integer seed.

```terlan
let shuffled = products.query().filter(Product.by_warehouse("main")).shuffle(42);
shuffled.fetch(page)
```

PostgreSQL hashes the mapped key with the bound seed. Ordinary sorts
and the unique key break ties. Changing the seed invalidates the cursor.
Use a consistent snapshot if membership must stay fixed across reads.
The order is specific to PostgreSQL's hash implementation.

## Search text and rank matches

Start with one generated string column. `search` filters within the
authorized scope and orders matching rows by decreasing relevance.

```terlan
let terms = Product.field_description().full_text("red mugs");
products.query().search(terms).fetch(page)
```

Use `including` to extend the document with another string column from
the same model. Each SQL NULL contributes an empty document. Existing
sorts and the unique key break ties.

```terlan
import turlo.orm.FullText.WebSearch.

let terms = Product.field_description()
    .full_text(input, WebSearch)
    .including(Product.field_warehouse());

products.query()
    .filter(Product.field_quantity().greater_than(0))
    .order_by_quantity(descending = true)
    .search(terms)
    .keyset(20)
```

| Mode from `turlo.orm.FullText` | Interpretation |
| --- | --- |
| `Plain` (default) | Require all searchable words in any order. |
| `Phrase` | Match the words in order, accounting for stop words. |
| `WebSearch` | Accept quoted phrases, `OR` alternatives and minus-prefixed exclusions. |

The default `English` configuration applies stemming. Use
`full_text(input, language = Simple)` for tokens without stemming, or
`language = Configuration(name = "pg_catalog.french")` for another
installed configuration. Custom names and search terms are bound
parameters. PostgreSQL reports unknown configurations at execution.

Use `query.filter(terms.matches())` for filtering alone. This predicate
composes with `and_where` and `or_where`. Use `query.order_by_relevance(terms)`
to keep nonmatching rows in the results. Ranked pages preserve the
PostgreSQL score when resuming in either direction. Changing the search
terms, mode, document or language invalidates the rank cursor.

For an indexed search, match the document's configuration, physical
column names and order in a migration. The preceding two-column search
uses this expression on the inventory table.

```sql
CREATE INDEX products_search ON products USING gin ((
    to_tsvector('english', coalesce(product_description, '')) ||
    to_tsvector('english', coalesce(warehouse, ''))
));
```

The [PostgreSQL tests](../examples/inventory/scripts/VerifyFullText.terls)
check matching, score ties, binding and index eligibility with `EXPLAIN`.

## Find similar vectors

With pgvector installed in the PostgreSQL `public` schema, map a vector
column as you would any other field. The [example model](../tests/vectors/models)
maps the nullable `features` column to `embedding` of type `Option[Vector]`.

```terlan
import turlo.orm.Vectors.Vector.

let target = Vector([1.0, 0.0, 0.0]);
let field = Document.field_embedding();
let docs = Document.bind(pool, project);
docs.query().similar_to(field, target, 0.7).take(10)
```

This returns up to ten nearest documents with cosine similarity of at least
0.7. Use `.filter(field.similar_to(target, 0.7))` to preserve your own
ordering or `.order_by_distance(field, target)` to rank without a cutoff.
Zero vectors and SQL NULL never pass the similarity filter. Distance pages
use the local key to break ties and place NULL distances last.

Use `.with_embedding(Some(target))` on a draft. Public JSON fields use
nonempty arrays of numbers or `null` for nullable columns. PostgreSQL
checks the dimension and stores single-precision components.
Run `make test-vectors-db` for the [isolated pgvector test](../tests/vectors/VerifyVectors.terls).

## Rank rows by priority

Pass an ordered list of typed filters to `rank_by`. For example, show
the requested product first, then low stock, then everything else.

```terlan
let quantity = Product.field_quantity();
products.query()
    .filter(quantity.greater_than(0))
    .order_by_quantity()
    .rank_by([Product.by_code(requested), quantity.less_than(5)])
    .fetch(page)
```

The first matching filter wins. Use `Product.by_description(None)` for a
NULL priority. An empty list keeps the original order. Apply filters and
ordinary sorts before ranking. Those sorts break ties within each rank,
followed by the unique key. All values are bound parameters.

## Rank by a related count

Show warehouses with the most low-stock products first.

```terlan
let low = Product.field_warehouse().values([Product.field_quantity().less_than(5)]);
warehouses.query()
    .order_by_count(Warehouse.field_depot(), low, descending = true)
    .fetch(page)
```

The generated query counts matching values in the warehouse's project.
Duplicates count separately. Warehouses without matches have a count
of zero. Omit `descending` for the smallest count first.

Both ranked selections support `fetch`, `simple`, `keyset` and
`keyset_before`. A cursor captures the computed rank and the tie-breakers.
Rebuilding the same priorities works across calls. Changing the ranking
or its bound values returns `IncompatibleCursor`. Keep the same filters
and use a consistent snapshot if related rows can change between pages.

## Sort by a grouped scalar

Order warehouses by the largest quantity of any product they hold.

```terlan
let peak = Product.field_warehouse().grouped().max_quantity();
when {
    Ok(sorted) <- warehouses.query().order_by_group(Warehouse.field_depot(), peak)
} else { Err(reason) -> Err(reason) };
sorted.fetch(page)
```

The outer field and grouping key must have the same type. Each warehouse
gets one scalar from its own project. Use a minimum, maximum, sum or
average. Filters on `grouped` select the inputs and `having` selects which
groups qualify. Missing groups and groups with only NULL inputs give
SQL NULL. They sort last by default and first with `descending = true`.

The result supports `fetch`, `simple`, `keyset` and `keyset_before`.
Cursors preserve PostgreSQL decimal values exactly and distinguish empty
text from NULL. Ordinary field sorts and the unique key break ties.
An inequality on the target returns `NonScalarGroup` because several groups
could match one row. A projection without a database aggregate returns
`MissingGroupOutput`.

## Sort by a field from one related row

To sort warehouses by the code of their best-stocked product, select
the product with the largest quantity in each warehouse. Then order
the warehouses by the selected code.

```terlan
let code = Product.field_code().first_per(
    Product.field_warehouse(), Product.field_quantity(), descending = true
);
warehouses.query().order_by_related(Warehouse.field_depot(), code).fetch(page)
```

The receiver of `first_per` is the value to return. The first argument
groups candidates by the matching key. The second orders them within
each group. For the latest record, use a timestamp as the second argument
with `descending = true`. The smallest unique key breaks ties. Use
`matching = [Product.by_quantity(5)]` to restrict the candidates before
selecting a row.

The outer query supplies the scope and connection. Its own filters
restrict the warehouses. Use `order_by_related(depot, code, descending = true)`
to reverse the warehouse ranking independently. A missing row or a NULL
on the selected row gives a NULL rank. The query never skips to a later
candidate to find a non-null value.

Use `fetch`, `simple`, `keyset` or `keyset_before` on the ranked query.
Keep both orders and the candidate filters unchanged when resuming.

---

Previous · [Scoped queries and filtering](queries.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Pagination and streaming](pagination.md)
