[Documentation](REFERENCE.md) / Testing and operations

# Application testing

## Test a complete application

Run `terlc run scripts/FeatureTest.terls` in a new app. The [generated
test](../templates/api/FeatureTest.terls.in) boots the application once, visits
`/health`, checks the exit status of `about --json` and runs shutdown hooks.
Add assertions inside `smoke` for your own routes and commands.

```terlan
let browser = Browser(app.router()).bearer(token);
let created = browser.post("/projects", {name: "Orchard"});
assert(created.status(201));
assert(created.json_is("data.name", "Orchard"));
let invalid = created.next.post("/projects", {name: ""});
assert(invalid.invalid("name", "blank"));
```

[Browser](../src/turlo/testing/Testing.terl) sends the token through the authorization
header. The application's filters still decide access. Follow `visit.next`
to carry cookies forward or use `guest()` to clear both cookies and credentials.
Each browser models one secure origin with host-only cookies, path matching
and `Max-Age`. Domain cookies are skipped. Absolute `Expires` dates and
cross-site browser policies are outside this client. Use `advance(seconds)`
to obtain a new browser with a later clock. Negative steps and overflow
return `None`. Pass `browser.clock.seconds` explicitly to time-dependent code.
The host clock stays unchanged.

Use dotted paths like `data.0.name` for JSON. Comparisons use encoded JSON,
including object key order. A missing path fails even when expecting null.
For [Terlan HTML](templates.md#render-a-typed-terlan-html-view), inspect
`visit.response.body_text()` as in the [layout test](../examples/middleware/scripts/CheckViews.terls).

[DatabaseTesting.isolated](../src/turlo/testing/DatabaseTesting.terl) rolls back the
callback's transaction on success and failure. Use its connection for each
write. PostgreSQL sequence advances and writes on other connections persist.
Build fixtures with [Factories](../src/turlo/orm/Factories.terl).

The [parallel suites](../tests/Features.terls) show how to substitute dependencies.
Use [EventTesting.record](../src/turlo/testing/EventTesting.terl) with a projection
of the fields you want to compare. Register the recorder with `listen`,
`queued` or both, check delivery order with `heard` and `queued`, then
call `close()`. Project only fields safe to write to temporary files.
Use one mail inbox per test actor, a separate `Files.isolated` volume per
suite and an `ExpectedRequest` for each outbound HTTP call.
Run `make test-features test-views` locally and `make test-features-db`
with Docker for the concurrent PostgreSQL checks.

## Test filters and handlers without a server

Use `TestClient` from a Terlan test script to run the application's complete
router, including grouped filters, handlers, recovery, and response middleware:

```terlan
import std.http.Request.
import middleware.Http.
import turlo.testing.TestClient.TestClient.

let client = TestClient(Http.router());
let response = client.send(Request(path = "/verbs/items/42"));
assert(response.status_code() == 200);
assert(response.header_values("x-method") == ["GET"]);
```

The client uses the current script's VM and the same routing pipeline as serving.
Construct the router with application dependencies or fakes before passing it
to the client. Each call owns its callback children and releases them when the
request ends; detached work retains its independent lifetime. Route matching
supplies decoded parameters, replacing any `params` in the input fixture.
Unmatched requests return 404. HEAD prefers explicit HEAD routes, falls back to
GET, and returns an empty body after running the selected pipeline.

Requests receive host context. `Request.with_context(...)` supplies an explicit
fixture; the VM assigns the executing actor identity. The calling test's ambient
context is restored afterward. Supply `query_string` separately from `path`, as
with the ordinary request constructor below.

`TestClient` exposes source response metadata and buffered bodies. It does not
open response files, consume streams, or generate transport headers. Use served
tests for SSE/WebSocket handshakes, file/stream delivery, transport deadlines,
and disconnects. The client runs through the script executor and does not add
a separate request timeout.

Construct an ordinary request and call the application's filter or handler:

```terlan
let request = Request(
    method = "POST",
    path = "/items/42",
    headers = [{"Content-Type", "application/json"}],
    params = [{"id", "42"}],
    query_string = "preview=true",
    body = "{\"title\":\"Example\"}",
);
let response = handler(request);
assert(response.status_code() == 201);
assert(response.content_type() == "application/json; charset=utf-8");
```

`Request()` defaults to `GET /` with empty metadata and body. Header names are
normalized; duplicate header lookup selects the last value, while cookie lookup
uses the first Cookie header, matching the source accessors used for served
requests. Route parameters and query text are explicit fixture inputs. This
constructor does not perform route matching or HTTP parsing.

Responses expose `status_code()`, `content_type()`, `header_values(name)`, and
`body_text()`. Header values preserve stored defaults and explicit values in
order; transport-generated headers are not included. `body_text()` returns
`Some(text)` for buffered text, HTML, and JSON, and `None` for files or streams.
Inspecting a response does not read files, consume a stream, or send a response.

Run `make test-middleware-unit` for the [application client checks](../examples/middleware/scripts/CheckTestClient.terls)
and [isolated filter checks](../examples/middleware/scripts/CheckFilters.terls).
`make test-middleware` runs these checks as well as the served HTTP regression.

For persistence-dependent handlers, inject the operation the application needs
when constructing its router. The tasks application accepts `CreateTask`, a
function from project and title to `Result[Int, Error]`:

```terlan
let client = TestClient(Http.router_with(settings, (project, title) -> Ok(41), Store.reader(None)));
```

`make test-client` runs the [tasks client checks](../examples/tasks/scripts/CheckTestClient.terls)
without a database connection. Separate routers use separate credentials and
write fakes. The checks exercise trimmed write arguments, created responses,
storage failure mapping, authentication challenges, project authorization, and
malformed or invalid input through the real routes. These application fakes
replace the write operation; they do not simulate PostgreSQL transactions or
SQL verification, which remain covered by the database integration checks.

---

Previous · [Broadcasting](broadcasting.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Test fixtures](fixtures.md)
