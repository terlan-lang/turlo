[Documentation](REFERENCE.md) / Views and live interfaces

# Live records and lists

## Live records

Use `Live[Product]` in a [Turlo view](endpoints.md#endpoint-views) to display the latest
committed state. The [product card](../examples/live/README.md) uses external
HTML. The [PostgreSQL example](../tests/stock/views/ProductCard.terl) uses inline
HTML. Both use the same declaration and text bindings.

```terlan
template ProductCard from "./product-card.terl.html" {
    product: Live[Product],
}.
```

```html
<article ng-app>
    <p>In stock: {product.quantity}</p>
    <button ng-post={reserve(product.code)}>Reserve one</button>
</article>
```

Declare the record and define `load(request: Request, code: String): Option[Product]`
in the view file. Check access on each call. Return `None` for a missing or
inaccessible record. The record needs a matching `code: String` and a
nonnegative `revision: Int`. Increase the revision atomically with each change.
Mount `Endpoints.mount(router)` once and call `ProductCard.render(request, "mug")`.
Turlo calls the loader for the initial HTML, stream admission and each refresh.
The POST handler must check write access independently.

Use one root with a bare `ng-app` as its last attribute and direct text slots
such as `{product.quantity}`. Use stable string, boolean or numeric field types.
Place a server-only label inside an element ending in ` ng-non-bindable>`.
The initial HTML still includes that label. Only observed fields enter the
AngularTS model. Repeated bindings share one subscription. No application
JavaScript or manual stream route is needed.

The current [stream](../src/turlo/live/Live.terl) reads the latest snapshot every
750 ms per connection. Budget for these reads even when idle. Each frame
contains the projected values and a decimal revision. The browser ignores
duplicate and older frames. Reconnecting recovers current state and can skip
intermediate revisions. Loss of access closes the stream. Reload to renew
the session-bound URL after its lifetime expires (five minutes by default).

## Live lists

In the [live stock example](../tests/stock/views/StockList.terl), a button calls a Terlan function to reserve an item. When someone reserves the last one, it disappears from every open list of available products. Turlo and AngularTS keep the lists in sync without any handwritten JavaScript.

Use `Live[List[Product]]` for the current page of an authorized query.
The [stock view](../tests/stock/views/StockList.terl) shows the first two available
products ordered by descending quantity, with product code breaking ties.

```terlan
template StockList {
    products: Live[List[Product]] = Live(stock()),
} -> html {
    <ul ng-app>
        <li ng-repeat="product in products">
            <span>{product.title}</span>
            <output>{product.quantity}</output>
            <button ng-post={reserve(product.sku)}>Reserve one</button>
        </li>
    </ul>
}.
```

For an unfiltered list, the server defines a zero-argument factory. Turlo calls it on initial
render and every refresh.

```terlan
stock(): Live.Source[Product] ->
    Source(read = load, identify = (item: Product) -> item.sku).
```

`load(request: Request, project: String): Option[{Int, List[Product]}]`
must recheck access and return the revision and ordered rows together. Use
`Some({revision, []})` for an empty page and `None` for lost access or a
failed read. Read the revision and rows consistently. Advance the revision in
the same transaction as any change affecting order, membership or displayed
values, including deletions and changes to rows outside the current page.
The [PostgreSQL fixture](../tests/stock/List.mts) uses a trigger for that purpose.

With the generated registry mounted, call `StockList.render(request, "shop")`.
Turlo renders the first page on the server. When AngularTS starts, it replaces
the static rows with one keyed repeat. One SSE subscription carries the entire
page. A newer snapshot can fill a vacancy, move a row or clear the page.
Each row has a stable identity within the session. The generated GET and POST
links capture `product.sku` and expire with the page. Check current access
again in each handler, including when a previously visible row has left the page.

The first version supports one repeat in the exact form shown above, direct
scalar text slots and actions on a direct String field. Omitting the factory
keeps the original `load(request, project)` and `row.code` convention.
Each identity must be a unique,
nonempty string of at most 512 bytes. Keep pages within 100 rows and the
65,536-byte SSE limit, including generated links. The same 750 ms refresh
interval and link lifetime as [live records](#live-records) apply. Run
`make test-live-types-db` for both browser examples with PostgreSQL.

### Running live pages on multiple replicas

The default HTTP session belongs to one server process. A second replica
can observe committed stock changes and events through PostgreSQL, but
it cannot resume the first replica's browser session. Keep a browser's
requests on the issuing process while its page is active. When that
process goes away, reload the page to establish a new session and issue
fresh bindings. Applications with session-based authentication may
require sign-in again.

Run `make test-replicas-db` with Docker, the PostgreSQL-enabled toolchain
and Playwright configured as for the Live Types test. The [replica test](../tests/stock/Replicas.mts)
uses two independent servers behind one origin. It checks cross-replica
updates, rejection of the old session's links after shutdown and recovery
after a fresh page load.

### Filtered live queries

Declare the input and pass it to the source factory. The [stock fixture](../tests/stock/views/StockList.terl)
imports its row type and source from the [catalog](../tests/stock/Catalog.terl).
The catalog supplies the authorized rows and their stable SKU. PostgreSQL
and a materialized HTTP catalog share the same template. Native builds
require a compiler with imported template field support.

```terlan
import tickets.Catalog.{Product, stock}.
import tickets.turlo_views.ProductCard.reserve.

template StockList {
    search: String = "",
    products: Live[List[Product]] = Live(stock(search)),
} -> html {
    <section ng-app>
        <input type="search" ng-model="search" aria-label="Search stock">
        <ul>
            <li ng-repeat="product in products">
                {product.title} {product.quantity}
                <button ng-post={reserve(product.sku)}>Reserve one</button>
            </li>
        </ul>
    </section>
}.
```

Use one text or search input before the repeat. Its `ng-model` must match
the String passed to the factory. The declaration above starts with `""`.
Each edit clears the rows and closes the old stream. After 150 ms
without another edit, Turlo opens `GET /_turlo/live/<opaque>?q=c` for a
search of `c`. Clearing the input removes the query string. A new search can
return a different page at the same revision. Late messages from the old
stream are ignored.

Keep secrets out of the URL. Turlo accepts one public search value up to
256 UTF-8 bytes and rejects ASCII controls. The session-bound link supplies
the private scope. Recheck access on every read. Filter on positive stock and
the search term before sorting and limiting the page. See [Catalog](../tests/stock/Catalog.terl)
for both adapters.

### Reserve the last unit

The [stock module](../tests/stock/Stock.terl) defines eligibility once.

```terlan
pub available(): StockItemFilter ->
    StockItem.by_permitted(true).and_where(StockItem.field_quantity().greater_than(0)).
```

The catalog applies `.filter(Stock.available())` before searching and
paging. The reservation applies the same predicate to `adjust_quantity(code, -1)`
inside the transaction and checks the current grant. If two people try to
reserve the last unit, only one update can match. The other receives HTTP 409.

The successful POST returns `{"reserved":true}`. The database advances the
list revision in the same transaction. On refresh the authorized query
excludes the sold-out product. AngularTS updates the repeat in every
subscribed tab, preserving the other rows by key. When another product
qualifies for the page, it appears with its own reservation button. The
template needs no quantity check or code to remove or replace a row.

### Embedding live lists

Use a hyphenated tag for a live list. A parent can supply a quoted search
or pass its own typed field. Save this as `views/Inventory.terl`.

```terlan
template Inventory { initial: String, } -> html {
    <main ng-app>
        <stock-list search={initial}></stock-list>
        <stock-list search="B"></stock-list>
    </main>
}.
```

Call `Inventory.render(request, "shop", "A")` with the generated endpoints mounted.
The first list starts with `A` and the second with `B`. Each search applies
to the server-rendered rows, AngularTS input and first SSE request. Editing
one input leaves the other instance alone.

With `search: String = ""` or another quoted default, a parent can use
`<stock-list></stock-list>`. Declaring `search: String` makes the input
required. A parent that uses only literals or defaults can declare
`template Inventory {}`. The live collection comes from `Live(stock(search))`.
The parent cannot override that collection or the server-selected scope.

Turlo reports missing, unknown, repeated and incompatible inputs at the
opening tag in the inline source or external HTML file. For example, a
parent with `initial: Int` passing `search={initial}` gets
`<stock-list> expected search: String, found Int`. Failed generation
preserves the previous output.

The parent provides one AngularTS root and loads the generated entry once.
Each child reads the same server-selected scope with the original request.
If any read denies access, the whole page returns 403. Each list has its own
search model, action links and subscription. Removing one list closes its
stream. The remaining list continues to refresh.

Composition currently supports one scalar parent field and direct list
children with one public text filter each. Use paired tags without content.
Quoted literals use double quotes and exclude braces, backslashes and ASCII
controls. Pass dynamic text through the typed field. Keep scripts out of the parent.
Turlo removes the standard deferred `/static/js/static/index.js` entry from
embedded children. Nested parents are unsupported.

---

Previous · [Live events and endpoint functions](endpoints.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Resource generation](resources.md)
