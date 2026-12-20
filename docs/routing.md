[Documentation](REFERENCE.md) / HTTP and security

# Routing and signed URLs

## List mounted routes

From the example application directory, run `../../bin/turlo route list` to inspect the router used by the HTTP server.

```text
POST /tasks/preview
POST /projects/:project/tasks/draft
POST /projects/:project/tasks
GET /projects/:project/tasks
POST /projects/:project/notes/preview
GET /projects/:project/tasks/:id
PATCH /projects/:project/tasks/:id
```

The registered `route:list` command prints methods and paths in registration
order, including group prefixes. Use `turlo route list --json` to include
the route names. Discovery works offline without a database or running server.
The [tasks console](../examples/tasks/scripts/Console.terls) uses the same registry as generated apps.

## Register a resource

Use a singleton when a parent has one resource at a fixed path. Only the
actions you supply are mounted. The singleton has no index or member key.

```terlan
let profile = Singleton("profile").show(show, describe_show).update(edit, describe_edit);
let routes = RouteSet().singleton("/projects/:project/profile", profile);
```

Import `turlo.routing.Resources.{ResourceRoutes, Singleton}`. Use `.update` for
PATCH and `.replace` for PUT, with distinct reverse names. The optional
`.create` and `.edit` actions serve forms at the corresponding subpaths.
Call `profile.filter("update", guard)` before mounting to apply a
`RequestFilter` to just one action. Both singleton and collection filters
return a result. Handle `Err(UnknownRoute)` at startup so a typo cannot
expose an unfiltered action. Repeated checks run in registration order
until one responds. See [the dispatch and URL tests](../tests/Resources.terls).

For a model with `--public`, a string scope and a string or integer key,
the generator supplies read handlers and their OpenAPI descriptions.
Add `--write` or `--write-selected` to generate write handlers too.
The [inventory app](../examples/inventory/src/inventory/Http.terl) explicitly
registers all five actions with one declaration.

```terlan
let access = BearerScope(environment.get("TURLO_INVENTORY_PROJECT"), environment.get("TURLO_INVENTORY_TOKEN_SHA256"));
let storage = Session(url = environment.get("TERLAN_DATABASE_URL"));
let products = Product.crud("projects.products", "Product", access, storage);
let routes = RouteSet().resource("/projects/:project/products", products);
```

For a public model with a scoped `--belongs-to warehouse=Warehouse` link,
the generator also provides a nested detail action. Use the link name as
the path parameter. The generated action appends the child key.

```terlan
let routes = RouteSet().resource("/projects/:project/warehouses/:warehouse/products",
    Product.under_warehouse("warehouses.products", access, storage));
```

The binding checks access before opening storage, reads the scoped child
and compares its verified foreign key with the parent parameter. An absent
optional link or a different parent returns the same 404 as a missing child.
For a custom response, `Product.from_warehouse_route(access, request, storage)`
returns the bound record or the HTTP failure. These helpers support string
and integer parent keys. The [inventory example](../examples/inventory/src/inventory/Http.terl)
uses the same declaration for dispatch, URL generation and export.

Set the project and the SHA-256 digest of the bearer token in the server
environment. The policy checks the credential and matches its project to
the path before reading the key or pagination parameters. Missing credentials
return 401, a different project returns 403 and an unknown product returns
404. Invalid inputs return 422. Unavailable settings or storage return 503.
Offline OpenAPI export needs neither credentials nor a database connection.

The collection orders products by code. Request `?page=2&per_page=10` for the
second ten records. The default is 20 and the maximum is 100. Each item
uses the same public fields as the detail response. Use `Product.collection`
for read-only list and detail access, `Product.resource`
for detail alone, or `Product.detail` to inject a lookup as the
[tasks app](../examples/tasks/src/tasks/Resource.terl) does. Run
`make test-models-db` and `make test-inventory-http` from Turlo to exercise
the in-process client and the running server against PostgreSQL.

## Bind a resource by a unique field

Inventory identifies a specification by `id`. Its database also guarantees
one specification per product in each project. The model maps `product_code`
to `product` and includes it in `--public id,product`. Register either identity
or both under distinct paths.

```terlan
let routes = RouteSet()
    .resource("/projects/:tenant/specs",
        Specification.resource("specs", "Specification", access, storage))
    .resource("/projects/:tenant/by-product",
        Specification.resource_by_product("products", access, storage));
routes.url("products.show", Specification.route_parameters_by_product(record))
```

For a specification with ID `first` and product `one` in `path-a`, this
produces `Ok("/projects/path-a/by-product/one")`. Use
`Specification.route_parameters(record)` for the primary URL. The router
escapes the values. The alternate resource exposes only a detail GET.
Turlo generates it for a non-null public string or integer that forms a
complete unique key with the scope. A partial index or one component of
a wider key cannot establish that identity.

In a custom handler, `Specification.from_route_by_product(access, request, storage)`
authorizes the scope before parsing the parameter. It returns the record
or an HTTP error, including 422 for an invalid parameter, 404 for a missing
row and 503 for unavailable storage. Use `Specification.from_route` for the
primary key. On an already authorized query, `query.from_route_by_product(request)`
and `query.from_route(request)` retain its scope and predicates. They read only
the member parameter, return `Ok(None)` for invalid or unmatched values and
propagate storage errors. See the [inventory test](../examples/inventory/scripts/VerifyOneToOne.terls).

## Write through a generated resource

The same credential authorizes every action in this example. The path
supplies the project. Each successful write returns only the fields listed
in `--public`. These requests belong to one product lifecycle.

| Request | JSON body | Response |
| --- | --- | --- |
| `POST /projects/alpha/products` | `{"code":"nut","warehouse":"main"}` | 201 with database defaults and revision 1 |
| `PATCH /projects/alpha/products/nut` | `{"revision":1,"quantity":3,"description":null}` | 200 with the new quantity, null description and revision 2 |
| `DELETE /projects/alpha/products/nut` | `{"revision":2}` | 200 with the removed snapshot |

POST requires the caller-assigned key and required writable fields.
PostgreSQL supplies identity keys. Omitting a field on PATCH keeps its
stored value. Send null to clear a nullable column. DELETE accepts only
the current revision. A stale revision returns 409 and a missing row
returns 404.

Malformed JSON returns 400. Unknown fields, invalid scalar types, protected
keys, negative quantities, empty edits and invalid revisions return 422.
Database constraints such as warehouse existence still run
in PostgreSQL and a driver failure returns a generic 503. Compose individual
actions for additional business rules.

## Record an event before commit

The [task store](../examples/tasks/src/tasks/Store.terl) implements
`Created[TaskCreated, TaskRowRecord]` once. The listener receives the
transaction connection and inserted row. It writes a durable outbox event
using the database-assigned task ID. A listener error rolls back both writes.
Keep external delivery in the outbox worker because the transaction can
still fail after the listener returns.

```terlan
TaskRow.create_with(storage, project, NewTaskRow(title), TaskCreated)
```

For a single insert inside a transaction, call `TaskRow.create_on(connection, project, row, TaskCreated)`
and propagate errors to the enclosing transaction. For all five HTTP actions,
use `TaskRow.crud_with("projects.tasks", "Task", access, storage, TaskCreated)`.
The [generated resource test](../examples/tasks/scripts/VerifyCreation.terls)
checks this combination. The task app keeps its existing POST response
and reuses `TaskRow.title_rule()` for preview, draft, create and edit.
Generated handlers trim nonblank values before saving them.

## Compose individual actions

Import `turlo.routing.Resources.{Resource, ResourceRoutes}` and `turlo.routing.Routes.RouteSet`.
Declare the actions the application exposes. Each takes a request handler
and a deferred OpenAPI description.

```terlan
let products = Resource("projects.products", "code")
    .index(list_products, describe_index)
    .store(create_product, describe_store)
    .show(show_product, describe_show)
    .update(edit_product, describe_update)
    .destroy(delete_product, describe_destroy);
let routes = RouteSet().resource("/projects/:project/products", products);
```

The first argument supplies the route name prefix. The second names the
member parameter and defaults to `id`. Index and store use GET and POST
on the collection. Show, update and destroy use GET, PATCH and DELETE on
the member path. Add `replace` for PUT. For example, `projects.products.show`
resolves to `/projects/:project/products/:code` with both parameters supplied.
An optional third argument to `update` overrides its name suffix.

Resource registration preserves declaration order. It never grants access
to a project or looks up a record. Apply the authorization policy inside
each protected handler before binding its scoped key. The [resource test](../tests/Resources.terls)
checks dispatch, URL encoding, omitted actions and OpenAPI paths.

## Compose routes and generate URLs

`Route` pairs an HTTP method and path with a handler and an operation-description
function. `RouteSet` collects immutable declarations through receiver methods:

```terlan
let items = RouteSet()
    .add(Route(Get, "/:item", show_item, describe_item).named("items.show"))
    .add(Route(Post, "/", create_item, describe_create));
let routes = RouteSet().group("/projects/:project/items", items);
let router = routes.mount(Router());
let url = routes.url("items.show", Map({"project", "alpha"}, {"item", "a b"}));
// Ok("/projects/alpha/items/a%20b")
```

Import `Route`, `RouteSet`, and the required method markers from `turlo.routing.Routes`.
The seven markers are `Get`, `Post`, `Put`, `Patch`, `Delete`, `Head`, and
`Options`. Handlers accept `Request` and return `Response`; description functions
return `Json`. `OpenApi.paths(Json.object(), routes)` exports the same paths and
methods that `routes.mount(router)` registers. Groups share a path prefix and
retain registration order. To apply middleware to a group, mount its `RouteSet`
inside the standard router's `.group(prefix, configure)` callback.

`routes.url(name, parameters)` returns `Result[String, UrlError]`. It supports
`:name`, `:name.json` (including multi-part suffixes such as `.tar.gz`), and
`{name:String}`, `{name:Int}`, and `{name:Bool}` captures. Names begin with a
lowercase ASCII letter, matching the HTTP router. Values are percent-encoded as UTF-8 path segments, including
slashes, percent signs, spaces, and Unicode. Empty and dot-segment values are
invalid; integer and boolean captures must match their declared types. Additional
map keys are ignored. Unknown names, duplicate names, missing values, invalid
values, and unsupported patterns have distinct typed errors.

A final `*` captures a path remainder. Supply its raw value under the `"*"` key:
`routes.url("files", Map({"*", "docs/café report.txt"}))` generates
`/files/docs/caf%C3%A9%20report.txt` for `/files/*`. Each component is encoded
separately, preserving slash separators. An empty value generates `/files/`;
an absent key is a `MissingParameter`. Leading/trailing slashes, empty interior
components, and `.` or `..` components are invalid values. The global fallback
pattern `*` has no capture and cannot generate a named URL; `/*` does support
the wildcard key. Names are global within a `RouteSet`; groups do not rename them.

Suffix captures append their literal suffix after encoding the value. Their
OpenAPI path keeps that suffix, for example `/{file}.tar.gz`. Wildcard routes use
the `x-turlo-catch-all` extension described below.

Run `make test-route-composition` for the direct checks and `make test-middleware`
for the served method and URL round-trip checks. [Route API](../src/turlo/routing/Routes.terl)
· [Direct tests](../tests/RouteComposition.terls)

## Sign named links

Use a fixed public origin from application configuration. Omit the trailing
slash and default port. Supply a generated model key or a record whose
fields match the route captures. All fields must be strings, integers or
booleans. The named route handles encoding and checks required captures.

```terlan
import turlo.routing.Links.
import turlo.routing.RouterFilters.RouterFilters.

// In an issuer with a configured secret and an absolute Unix deadline
when {
    Ok(site) <- Links.origin("https://inventory.test");
    Ok(signer) <- site.signing(secret);
    Ok(url) <- signer.temporary(routes, "products.show", key, deadline)
} else { _ -> Response.text("Link unavailable", 503) };
Response().json({url: url}).
```

Use `site.absolute(routes, name, key)` for a public URL or
`signer.signed(routes, name, key)` for a signature without a deadline.
`RouteFailure.reason` preserves lookup and parameter errors. See the
[inventory example](../examples/inventory/scripts/CheckLinks.terls).

Mount the protected routes with
`routes.mount(Router().filter(LinkFilter(base, secret)))`.
This captures configuration at startup and parses the origin during
dispatch. Invalid configuration returns 503. Use an independent random
secret of at least 32 bytes. The compiler and serving runtime must both
include the `std.crypto.Hash` HMAC bindings.

The signature covers the HTTP method, configured origin, encoded path and
optional expiry. A modified or extra query field, a mismatched Host or
a request at or after the deadline returns 403. The configured scheme is
authoritative. Enforce HTTPS at the listener. Direct mode ignores forwarded
headers. For a private backend, use
`LinkFilter(base, secret).behind_proxy("backend:8080")`.
Restrict that listener to your trusted proxy. It must set the backend Host
and replace X-Forwarded-Host and X-Forwarded-Proto with the public values.
The request API cannot authenticate the proxy peer.

Run `make test-links test-model-links test-links-http` for the fresh application,
generated keys and [served HTML report](../tests/links/src/links/Http.terl).

---

Previous · [Running an API](deployment.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Middleware](middleware.md)
