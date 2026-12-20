# A live product card

Run the workspace CLI from this directory with Terlan 0.0.11. Turlo supplies AngularTS and generates the template bindings before the build.

```sh
../../bin/turlo build
_build/bin/live --host 127.0.0.1 --port 8080
```

Open [the product card](http://127.0.0.1:8080/product) in two tabs in the same
browser session. Choose **Reserve one** in either tab. Both stock labels change
from **In stock: 7** to **In stock: 6**. Only the tab that sent the command
shows **Reserved one**. **Check stock** displays the result of an explicit
read. A private window has its own stock. Reload to renew the links after five minutes.

## How the button reaches Terlan

[ProductCard.terl](views/ProductCard.terl) imports the two [handlers](src/live/Products.terl)
and declares a typed view. The application owns the record and the business rules.

```terlan
template ProductCard from "./product-card.terl.html" {
    product: Live[Product],
}.
```

The [external HTML](views/product-card.terl.html) passes the mug's key directly.

```html
<p>In stock: {product.quantity}</p>
<button ng-get={check_stock(product.code)} on-success="result = $res" on-error="result = $res">Check stock</button>
<button ng-post={reserve(product.code)} on-success="result = $res" on-error="result = $res">Reserve one</button>
```

The [server](src/live/Http.terl) calls `Endpoints.mount(Router())` once for all
views and `ProductCard.render(request, "mug", seconds)` for a page. Turlo binds
the key to the visitor's session while rendering. Only an opaque URL reaches
the browser. AngularTS makes the request on click.

For a small page, use the [inline declaration](../../tests/tickets/views/TicketCard.terl)
in a Turlo view. Both forms generate ordinary external Terlan HTML and typed
Terlan modules. See [generation rules](../../docs/endpoints.md#endpoint-views).

The [framework](../../src/turlo/live/EndpointFunctions.terl) authenticates the method,
session and expiry before dispatch. AngularTS sends the CSRF header on POST.
Bind one string key of up to 512 bytes. The same link can be used again until
expiry. Keep GET handlers read-only and check current authorization on each call.

This demo keeps seven mugs per session in the default server session store.
It demonstrates callback dispatch on one server. Shared inventory needs a
transactional stock check and update. See the [PostgreSQL view](../../tests/stock/views/ProductCard.terl)
for a shared inventory. Both views provide a `load(request, code)` function.
Turlo uses it for the initial page and to read the latest authorized stock
over server-sent events. AngularTS updates the quantity without replacing
the page or resetting Compact view. See [Live records](../../docs/live.md#live-records).

The title and description render with JavaScript disabled. With AngularTS active,
**Compact view** toggles the description locally. The server escapes the title
and `ng-non-bindable` keeps text like `{{3+4}}` literal.

Run `make test-endpoints` from the Turlo root to check the HTML, CSRF,
wrong methods, tampering, session isolation, expiry, renewal and sold-out handling over HTTP.
The fixture sets `TURLO_ENDPOINT_SECONDS=5` and requires curl.

Run `make test-live-product` for the browser example or `make test-live-types-db`
for the shared PostgreSQL example. The tests use Playwright and Chromium.
