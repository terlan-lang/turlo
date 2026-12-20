[Documentation](REFERENCE.md) / Querying data

# Pagination and streaming

## Read an arbitrary window

Use `take` to skip a zero-based offset and read up to the requested
number of records. For example, skip the first three products and
return the next ten.

```terlan
products.query().order_by_quantity(descending = true).take(10, offset = 3)
```

The offset defaults to zero. A valid selection with a zero limit returns
an empty list without querying. Negative bounds return `InvalidPageResult`.
The same method works on ranked selections and unions. It returns a
list without a total count or lookahead. Use `fetch` for page metadata
or `keyset` for continued traversal across changing offsets.

Use `take_projected` when a window needs only a few fields. For example,
rank one product first, then read the next three codes and descriptions.

```terlan
let fields = Product.column_code().and_select(Product.column_description());
products.query().order_by_quantity(descending = true)
    .rank_by([Product.by_code("featured")])
    .take_projected(3, fields, offset = 1)
```

The offset skips the first result even if the featured product is absent.
The result preserves nullable descriptions as `Option[String]`. An ordinary
query or union accepts the same projection. Only the requested fields,
their null markers and any computed rank are selected. Sort columns can
stay outside the projection. Unions combine keys before applying the
window, preserving duplicate rows from `union_all`. Incompatible branches
return an error even at zero limit.

## Limit rows per group

To show the three best-stocked products in each warehouse, choose the
order first and then apply the limit.

```terlan
products.query()
    .filter(Product.field_quantity().greater_than(0))
    .order_by_quantity(descending = true)
    .limit_per(Product.field_warehouse(), 3)
```

Filters run before the limit. The unique key breaks ties. Use
`offset = 3` to skip the first three rows **in each warehouse**.
NULL keys form one group. The result is a single list in query order.
The limit applies separately to every group, so bound the number of
groups when reading large tables. A zero limit skips the database.
Negative limits and offsets return `InvalidPageResult`.

## Page children for several parents

When you already have the parent keys, pass a validated `Page` to the
generated inverse query. This example reads the second page of three
products for each warehouse and loads the backup warehouses for those
products.

```terlan
let ordered = products.query().order_by_quantity(descending = true);
let selected = ordered.include([Product.backup_link()]);
selected.load_for_warehouse(keys, page)
```

Here `page` comes from `Pagination(default_size = 3).page(2)` after handling
the result. For records alone use `ordered.for_warehouse(keys, page)`.
Both calls preserve the input key order, including repeated keys.
Absent, out-of-scope and exhausted parents each keep an empty list.
An empty key list skips storage. The eager loader batches links across
the visible children only. Omitting the page on `load_for_warehouse`
still loads every matching child.

## Process ordered batches

To process many products in bounded batches, pass a consumer to `chunk`.

```terlan
products.query().order_by_warehouse().chunk(100, exporter)
```

The exporter implements `ChunkConsumer[Exporter, ProductRecord]` from
`turlo.orm.Pagination`. Its `consume(items: List[ProductRecord]): Result[Bool, Error]`
method receives one nonempty batch at a time. Return `Ok(true)` to continue,
`Ok(false)` to stop after this batch, or `Err(reason)` to abort. The
[inventory example](../examples/inventory/scripts/VerifyChunks.terls) shows a
consumer and a statement listener recording the order of calls.

`chunk` returns the number of records delivered, including a batch that
requested a stop. It rejects invalid sizes before querying. It reads one
offset page per batch with a single lookahead row and no count query.
An empty selection takes one read and never calls the consumer. Inserts,
deletes or changes to the sort keys between reads can shift offsets.
Keep the selection stable or use a transaction with a consistent snapshot.

Use `chunk_by_key` when processing a batch removes those records from
the selection. For example, a consumer can change the quantity of each
pending product without shifting the next batch past unprocessed products.

```terlan
products.query().filter(Product.by_quantity(0)).chunk_by_key(100, processor)
```

To load a relationship for each batch, give either traversal a loader
and a visitor. The loader receives visible rows in query order. The
visitor receives its typed results. For example, pass an application
function `export_batch` that accepts `List[ProductRelations]` and returns
`Result[Bool, Error]`.

```terlan
products.query().chunk_by_key(100,
    (rows: List[ProductRecord]) -> products.load_links(rows, [Product.warehouse_link()]),
    export_batch)
```

The loader must return one result per row in the same order. Turlo
checks the batch length before calling the visitor. Either error stops
the traversal. Returning `Ok(false)` from the visitor includes that batch
in the delivered count. Empty selections call neither function.

The original rows determine the next offset or key, so the loader can
return values without IDs. The [inventory example](../examples/inventory/scripts/VerifyChunkLoads.terls)
visits filtered product counts for each warehouse and checks SQL reads
for forward and reverse traversal.

Use `each_by_key` to visit individual records. The generated visitor
constructor accepts a callback. For example, stop after visiting a
particular product in descending key order.

```terlan
let visitor = ProductVisitor((row: ProductRecord) -> Ok(row.key.code != "b"));
products.query().order_by(ProductDescending).each_by_key(100, visitor)
```

For keys `c`, `b`, `a`, the result is `Ok(2)`. The visitor sees `c`
and `b`. A false response stops the current page immediately. An error
propagates without another read. The query can already have fetched
the rest of the page and one lookahead row. Each page uses a fresh
selection on the bound pool or transaction. Keep ordering values stable
for unvisited records. Use the same visitor with `Product.stream_in`
to read from a PostgreSQL cursor in one transaction.

The [inventory test](../examples/inventory/scripts/VerifyKeysets.terls)
checks query counts, cancellation within a page, a visitor error and
descending batches that change their own selection.

Each read continues strictly beyond the last delivered sort values and
scoped key. Use `keyset` to control the same traversal one window at a time.

```terlan
let selected = products.query().order_by_description(true).order_by_quantity();
when {
    Ok(first) <- selected.keyset(25);
    Some(cursor) <- first.next
} else {
    Err(reason) -> Err(reason);
    None -> Ok([])
};
when { Ok(second) <- selected.keyset(25, Some(cursor)) }
else { Err(reason) -> Err(reason) };
Ok(second.data)
```

## Select fields in a cursor window

Use `keyset_projected` to return a typed projection from an ordinary or
ranked query. For example, return just the product codes in quantity order.

```terlan
let selected = products.query().order_by_quantity();
let codes = Product.column_code();
selected.keyset_projected(25, codes)
```

Turlo selects the requested fields, the ordering columns and the key
that breaks ties. A ranked query also computes its rank. The caller sees
only the projected values in `data`. The extra lookahead row determines
whether another window exists and never goes through the projection decoder.

Pass `window.next` as the third argument to continue forward, or call
`selected.keyset_before_projected(25, codes, window.previous)` to move
backward. In-process windows can switch projections or resume a full
record query with the same scope, filters, order and ranking.

For HTTP responses, use the same `CursorPages` settings as for `paginate`.

```terlan
let fields = Product.column_code().and_select(Product.column_quantity());
selected.paginate_projected(request, pages, fields)
```

The authenticated cursor includes the SQL selection in its query identity.
Keep that selection stable when following page links. Selecting a different
set of database columns invalidates the cursor before another read.
Choose fields the current caller is authorized to see.

## Move backward through a query

Each window contains `data`, `previous` and `next`. Pass `next` to
`keyset` or `previous` to `keyset_before`. Stop when the cursor for that
direction is `None`. Omitting the cursor starts at the beginning for
`keyset` and at the end for `keyset_before`.

```terlan
let selected = products.query().order_by_description(true).order_by_quantity();
when {
    Ok(last) <- selected.keyset_before(25);
    Some(cursor) <- last.previous
} else {
    Err(reason) -> Err(reason);
    None -> Ok([])
};
when { Ok(prior) <- selected.keyset_before(25, Some(cursor)) }
else { Err(reason) -> Err(reason) };
Ok(prior.data)
```

Rows always appear in the requested sort order. Each query reads at most
one extra row to check for another window in the scan direction. A resumed
window uses its opposite edge to return toward the starting point. Empty
windows have neither cursor. Code constructing a `Window` directly must
now supply `previous` alongside `next`.

The typed cursor
is for use inside the application. Keep the same filters when resuming.
Changing the project or sort order returns `IncompatibleCursor` before
the mapper issues SQL. A cursor captures the former row's sort values
even if the row is deleted. Changing sort values while traversing can
still move rows across the boundary. Use a consistent snapshot when
you need a fixed view of concurrent changes.

## Paginate a query over HTTP

For numbered pages, read the request once and pass the validated page
to the generated query. The compact `body()` stays available.

```terlan
import turlo.orm.Pagination.{Pagination, error_response}.

let pages = Pagination(default_size = 25, name = "stock").append("q", search);
case pages.read(request) {
    Err(error) -> error_response(error);
    Ok(page) -> case products.query().fetch(page) {
        Ok(result) -> Response().json(result.map(Product.public_json).linked_body(side = 2));
        Err(_) -> Response.text("Unable to load products", 500)
    }
}
```

`result.links(side = 2)` returns typed navigation controls, including
gaps and disabled neighbors. The radius defaults to three and is limited
to 0 through 50. `result.scroll()` provides the parameter name and
current, previous and next numbers. `page.url(number)` checks for
offset overflow. Empty results use JSON null for both item positions.

To skip the total count, use `query.simple(page)` and pass the successful
window to `page.navigation(window)`. Its result supports `scroll()`,
`map(transform)` and `body()` without another database read.

Both numbered and cursor pages accept `.with_path("/catalog")` and
`.append("q", search)`. Use a local absolute path of unreserved ASCII
segments without a query, fragment or relative segments. Links default
to query-relative URLs. Appended values replace any inherited values
of that name. Append repeatedly to send multiple values. Cursor tokens
issued for a custom path can only be used at that destination.

### Load a batch for a page

Use `map` for a pure transformation of each row. Use `load` when the whole
visible batch needs a database lookup or another operation that can fail.
For example, load the warehouse for every product on a cursor page.

```terlan
when { Ok(page) <- products.query().paginate(request, pages) }
else { Err(reason) -> Err(reason) };
page.load((rows: List[ProductRecord]) ->
    products.load_links(rows, [Product.warehouse_link()]))
```

The result is a `Result[CursorPage[ProductRelations], Error]`. The
[inventory example](../examples/inventory/scripts/VerifyPageLoads.terls)
uses the same callback on a counted result from `fetch` and a simple
result from `page.navigation(window)`.

Turlo reads the base records first and passes only visible rows to the
loader. An empty page skips it. Return one value per row in input order.
Turlo checks the length and returns `InvalidPageResult` on a mismatch.
The loader owns ordering. Its errors pass through unchanged. Counts,
lookahead decisions and cursor links stay attached to the original query,
so output values can omit sort keys.

### Authenticated cursor pages

Use the same scoped, authorized query on every request. Give the
application a dedicated, stable key containing 32 random bytes encoded
as unpadded base64url. Load it from server configuration.

```terlan
import turlo.orm.CursorPages.{CursorPages, InvalidCursor}.

let pages = CursorPages(key, name = "stock", default_size = 25);
let selected = products.query().order_by_quantity(descending = true);
case selected.paginate(request, pages) {
    Ok(page) -> Response().json(page.map(Product.public_json).body());
    Err(reason) -> if {
        reason.code == InvalidCursor -> Response.text("Invalid cursor", 422);
        _ -> Response.text("Unable to load products", 500)
    }
}
```

Omit the cursor for the initial window. Follow `next_page_url` or
`prev_page_url` as supplied. The JSON body includes
`data`, `path`, `per_page`, `next_cursor`, `prev_cursor` and both links.
Unavailable directions are JSON null. The default name is `cursor`.
Use different names for separate lists. The default size is 20 and the
maximum is 100. A request may set `per_page` within the configured limit.
Combining an offset `page` with this API is invalid.

Links carry the cursor and size. Use `pages.with_query_string()` to
preserve other parameters, including repeated filters. Only enable this
when all query parameters may appear in links. The typed `page.scroll()`
provides the parameter name and current, previous and next positions.
The initial request has no current token. Mapping transforms visible
items and keeps the navigation metadata.

The encrypted cursor binds the path, model, parameter name, project,
filters, ranking and sort order. Altered or duplicated tokens return
`InvalidCursor` before SQL execution. Replacing the key or changing the
query can invalidate old links. Tokens have no independent expiry and
never grant access. Recheck permissions before each read. A boundary
larger than 4,096 encoded bytes returns `CursorTooLarge`. Prefer short
sort fields. The [request tests](../examples/inventory/scripts/VerifyCursorPages.terls)
show string and identity keys, ranked pages and router dispatch.

## Stream a selection

To read an ordered result one record at a time from a server cursor,
pass a visitor to the generated `stream_in` function.

```terlan
Product.stream_in(storage, project, exporter,
    size = 100, predicates = [Product.by_quantity(5)])
```

The visitor implements `StreamConsumer[Exporter, ProductRecord]` from
`turlo.database.PostgresStreams`. Its `visit(item: ProductRecord): Result[Bool, Error]`
method returns `Ok(true)` to continue, `Ok(false)` to stop after the current
record or an error to abort. The result counts delivered records. The
fetch size defaults to 100 and must be positive. A fetch may include
rows the visitor never sees.

For a custom order inside a transaction, bind the query to that connection.

```terlan
Product.bind(connection, project).query().order_by_warehouse()
    .stream(connection, exporter, size = 50)
```

The cursor holds a transaction open throughout delivery. Turlo declares
the SELECT once, fetches batches and closes the cursor on completion,
early stop or a returned error. A session commits its own transaction
on success and rolls it back on failure. A borrowed transaction stays
under the caller's control. Propagate errors to the owner for rollback.
The [stream test](../examples/inventory/scripts/VerifyStreams.terls) checks
the SQL events and cursor cleanup on the same transaction. Its large
selection delivers 16,385 records in 257 fetches of up to 64 rows.
Stopping at record 65 closes the cursor after two fetches.

The [cancellation check](../examples/inventory/scripts/VerifyStreamCancel.terls)
uses a separate database session to cancel an active fetch. The caller
receives the original PostgreSQL cancellation error. Rolling back removes
the cursor and discards pending writes on that connection.

The workspace runtime traces the actor's live values before each query.
It releases unreachable JSON values after copying the query parameters.
The next read tells the PostgreSQL worker which earlier rows it can drop.
Rows and nested JSON values kept by the caller remain readable. A visitor
that saves every result will still use memory proportional to the result.

The Linux [memory probe](../examples/inventory/scripts/MeasureStreamMemory.terls)
uses 8 KiB payloads and 32-row batches. Run it with `TERLAN_DATABASE_URL`
from `examples/inventory` to compare VM and worker resident memory during
complete reads, early stop and rollback on one pool. Earlier runtimes
can retain the full payload until the actor exits.

PostgreSQL sends each bounded batch as one JSON array. The mapper decodes
individual records locally, including the null markers for optional fields.
Size the batches to fit the worker's payload limit. Fetching and reading a
nonempty batch costs two worker requests before deadline checks or visitor
queries. For longer jobs, use resumable keyset windows and separate worker
lifetimes.

The workspace runtime allows 65,536 PostgreSQL calls per actor and up to
4,096 handle allocations for pools, transactions and rows combined. Earlier
workers can stop at 1,024 calls. All database operations on the actor share
these limits. A query and each field read count separately. The worker
reserves a final call for each open transaction. If a query returns
`DatabaseResourceLimit` from [PostgresSessions](../src/turlo/database/PostgresSessions.terl),
propagate the error so the transaction can roll back. Opening another pool
on the same actor does not reset its allowance.

[VerifyWorkerLifetime](../examples/inventory/scripts/VerifyWorkerLifetime.terls)
checks pool and transaction reads. To exercise the full call limit on a
disposable PostgreSQL database, set `TERLAN_DATABASE_URL` and run
`terlc run scripts/VerifyWorkerBudget.terls` from `examples/inventory`.
This longer diagnostic consumes the worker's remaining allowance on a single
row and checks that a transaction can still roll back.

To read just one column, use `products.query().select(Product.column_code())`.
It returns a `Result[List[String], Error]`. Combine columns from the same
model with `and_select` to get pairs. Use `map` when you want a named value.

```terlan
struct Stock { sku: String, available: Int }.

stock(pair: {String, Int}): Stock ->
    let {code, quantity} = pair;
    Stock(sku = code, available = quantity).
```

Inside a handler, reuse the projection across queries.

```terlan
let projection = Product.column_code().and_select(Product.column_quantity()).map(stock);
products.query().filter(Product.by_quantity(5)).order_by_warehouse().select(projection)
```

The database can sort by a column omitted from the result. The mapper
requests each selected field once and adds a null marker for optional
fields so SQL NULL remains distinct from JSON null. `select` reads all
matching rows in the bound scope into memory without a count query.

Choose the projection at the call that reads the rows. The same query can
return warehouse codes, then stock values, with the same filters and order.
For one product, add the key constraint and use `first(projection)`.

```terlan
let selected = products.query().filter(Product.by_quantity(5)).order_by_warehouse();
let warehouses = selected.select(Product.column_warehouse());
let items = selected.select(projection);
selected.filter(Product.by_code("a")).first(projection)
```

The last expression returns `Result[Option[Stock], Error]`. A missing key
or a product outside the selection returns `Ok(None)`.

---

Previous · [Ordering and search](ordering.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Collections and aggregates](collections.md)
