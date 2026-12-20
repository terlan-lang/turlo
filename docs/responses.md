[Documentation](REFERENCE.md) / HTTP and security

# Responses and OpenAPI

## Export OpenAPI with the Turlo CLI

From the Turlo checkout, add its CLI to your path and run it from the application directory.

```sh
export PATH="$PWD/bin:$PATH"
cd examples/tasks
turlo openapi export > openapi.json
```

`turlo --help` lists the available commands. The registered `openapi:export`
command writes OpenAPI 3.1 JSON to standard output. Set `TERLC` to choose
a compiler explicitly. Export works without a database connection or a
running server. The [CLI](../bin/turlo) still supports standalone `scripts/OpenApi.terls` files in older applications.

Each task route pairs a method, path, and handler with a function describing its operation. Serving, named URL generation, and exporting use the same `RouteSet` from `Http.routes_with(settings, writer, reader)`. The operation describes the request, authorization, and possible responses. For task creation this includes the required title and the 201 result after commit. `make test-openapi` exercises the command and checks the generated JSON. [Route registrations](../examples/tasks/src/tasks/Http.terl) · [Operation contracts](../examples/tasks/src/tasks/Contracts.terl) · [CLI test](../tests/OpenApi.terls)

Catch-all routes spanning multiple path segments are exported in
`paths["x-turlo-catch-all"]`. OpenAPI path parameters cannot contain unescaped
slashes, so an ordinary `{path}` parameter would misrepresent this behavior.
The extension is an array of entries with the original `pattern`, lowercase
`method`, route `name` (empty for unnamed routes), and the complete `operation`
returned by the route's description function. For example:

```json
{
  "x-turlo-catch-all": [{
    "pattern": "/files/*",
    "method": "get",
    "name": "files",
    "operation": {"responses": {"200": {"description": "File"}}}
  }]
}
```

This contract retains Turlo pattern syntax, including typed or colon captures
in group prefixes and an optional trailing slash after `*`. The final wildcard
uses the `"*"` parameter key and accepts an empty remainder. Named URL generation
encodes each remainder segment separately, preserving `/` separators. Entries
keep declaration order within the extension. `OpenApi.paths` updates the supplied
JSON builder; subsequent calls append to its extension arrays. The global `"*"` fallback is recorded separately in
`paths["x-turlo-fallbacks"]`, with the same entry fields; it is not a named
wildcard capture. Neither kind is emitted as an ordinary OpenAPI path.

Standard OpenAPI tools may ignore these extensions; client generation for these
routes requires extension-aware tooling. Ordinary routes still use standard path templates; their
description functions must declare the corresponding required path parameters.
See [OpenAPI path templating](https://spec.openapis.org/oas/v3.1.2.html#path-templating)
and [specification extensions](https://spec.openapis.org/oas/v3.1.0.html#specification-extensions).
`make test-openapi` verifies extension preservation, all seven methods, grouping,
root and trailing wildcards, global fallbacks, and composition with ordinary paths.

## Typed responses

Declare the public fields once with [Output](../src/turlo/http/Output.terl).
[Responses](../src/turlo/http/Responses.terl) uses that projection for each row
and the item schema in OpenAPI. The [tasks application](../examples/tasks/src/tasks/Listing.terl)
shares the same fields across creation, counted pages and cursor pages.

```terlan
let fields = Contracts.task_fields();
let output = CountedReply(fields, Pagination());
output.respond(result).
```

| Constructor | Action returns on success | Wire representation |
| --- | --- | --- |
| `Reply(fields)` | `T` | Public JSON properties, with an optional custom success status |
| `CollectionReply(fields)` | `List[T]` | JSON array in provider order |
| `CountedReply(fields, policy)` | `PageResult[T]` | Rows, page number, size, total, last page and continuation flag |
| `SimpleReply(fields, policy)` | `SimplePage[T]` | Rows, page number, size and continuation flag |
| `CursorReply(fields, policy)` | `CursorResult[T]` | Rows, size and an integer continuation key or null |
| `RedirectReply()` | `Location` from `Responses.local(path)` | HTTP 303 with a local Location header |
| `DownloadReply()` | Application-selected file path | Binary attachment served by Terlan |
| `StreamReply()` | `List[String]` | Ordered UTF-8 text chunks |

Use the same pagination policy for reading and describing a page.
Select and authorize file paths in application code. Relative paths must
exist in the deployed web package. For an external file, the trusted
runtime needs its directory in `TERLAN_SERVE_TRUSTED_FILE_ROOTS`.
The reports example grants a dedicated directory and passes the absolute
file path through startup configuration. The HTTP runtime reads files
into a buffer. The text stream takes a finite list, so bound
the input size even though the runtime limits pending writes.

For packaged servers, declare the request, output and operation as
factories. This keeps JSON construction out of router discovery.

```terlan
Responses.endpoint(Get, "/reports/:id", identifier,
    () -> DownloadReply(), () -> operation("downloadReport"), report).
```

With `Responses.endpoint`, each action returns a typed success or a `JsonProblem`.
The application supplies its domain failures in the operation. Turlo
adds input failures and the success status, headers and body schema.
Use `reply.route(method, path, input, operation, action)` when the
contracts have already been constructed outside router discovery.
Run `make test-responses` for projections and `make test-responses-http`
for the generated TypeScript client against the packaged application.

## Negotiate responses and report failures

Use `Responses.managed` when actions return domain errors. The
[reports application](../tests/replies/src/replies/Http.terl) shares one
[failure policy](../src/turlo/http/Failures.terl) across downloads, redirects,
streams and summaries. The application chooses which errors are public
and which fields each format may expose.

```terlan
let policy = FailurePolicy[Failure]()
    .on((error: Failure) -> error == MissingReport,
        JsonProblem(status = 404, code = "unknown_report",
            description = "Report missing", headers = []))
    .report_to(app.services.logger);
Responses.managed(Get, "/summary/:id", "summary",
    identifier, representations, policy, summary).
```

The first matching rule supplies the status, public code and fixed
headers. An unmapped action error returns `500 internal_error`. A
`Reporter` receives the operation ID, host request ID, status and
public code once per server failure. Keep callbacks short. They run
synchronously and receive no request body, credentials or raw error.
This policy handles typed action and decoding failures. Runtime crashes
and failures after the server starts writing a response remain host concerns.

For JSON successes, add `.with_text((row: Summary) -> row.title)` to
the reply factory to offer plain text as well. The selector is public
output and must omit private fields. [Accept](../src/turlo/http/Accept.terl)
uses the request's Accept header, media wildcards and q weights with up
to three fractional digits. A more specific range overrides a wildcard,
including `q=0`. The primary format wins equal preferences. Missing
Accept selects the primary format. Media parameters other than q are
unsupported. A request that excludes every success format receives an
empty 406 before the action runs. Redirects have no body to negotiate.

Errors support JSON and plain text. JSON carries the domain error code
or ordered validation details. Plain text carries the public code or
`invalid_request` for a client decoding error. Each managed response
includes `Vary: Accept`. The [generated client test](../tests/replies/contract.test.ts)
checks each format against the exported schemas and the incident log.

## Typed JSON endpoints

A [JsonEndpoint](../src/turlo/http/Endpoints.terl) binds a request decoder, a success
status, the output fields and an OpenAPI operation. Bind a public action with
`route` or pass an access filter and an action to `protected_route`. The latter
authorizes the request before reading the body. Both methods return an
ordinary `Route` that supports grouping, naming and offline export.

The [task preview](../examples/tasks/src/tasks/Contracts.terl) uses one field
for validation, input errors and its request schema.

```terlan
let input = NonblankInput[TaskDraft](NonblankText(name = "title"),
    (text: String) -> TaskDraft(title = text.trim()));
let preview = JsonEndpoint[TaskDraft, PreviewBody](
    input = input,
    success = JsonSuccess(status = 200, description = "Task preview"),
    output = JsonObject[PreviewBody]().text("title", (body: PreviewBody) -> body.title),
    operation = (responses: Json) -> Json.encode({operationId: "previewTask", responses: responses})
);
preview.route(Post, "/tasks/preview", (draft: TaskDraft) -> Ok({title: draft.title})).
```

The action returns `Result[PreviewBody, JsonProblem]`. A successful result
includes only the selected fields. Each selector fixes the wire name and
type and contributes one required property to the exported schema. Selectors
run only when encoding a successful response. The [projection](../src/turlo/http/Output.terl)
supports required strings and integers. See [typed responses](#typed-responses)
for collections, pages and other media types.

The operation callback runs during export. Preserve its response map and
add descriptions of access, action and middleware errors. For example, the
real preview adds quota responses with `RateLimits.document(responses)`.
Turlo derives the input errors and success response. The application still
declares which additional problems can occur. The [endpoint test](../tests/Endpoint.terls)
checks the rendered JSON alongside the generated schema. Run `make test-openapi`
to check these contracts and the CLI document.

## Typed tasks client

Run `make check-contracts` with Node 24 and npm to export the tasks application,
generate `examples/tasks/client/_build/api.d.ts` with `openapi-typescript` and
type-check the [client](../examples/tasks/client/client.ts). Regenerate after
changing the routes. This example uses `openapi-fetch`. API-only projects can skip Node entirely.

```ts
const api = tasksClient(baseUrl, token);
const { data, error } = await api.POST('/projects/{project}/tasks', {
  params: { path: { project: 'alpha' } },
  body: { title: 'Review the draft' },
});
if (data) console.log(data.id);
if (error?.error === 'blank_field') console.log(error.field);
```

Nonblank text rules export each 422 body as a separate `oneOf` alternative
with a JSON Schema `const`. That lets TypeScript narrow the field name from
the error code. Constraints such as nonblank text still require runtime
validation. For integer IDs above JavaScript's safe integer range, choose
a lossless representation before using them in a browser.

`make test-db-contracts` also starts a disposable PostgreSQL 18 database
and the compiled tasks server. The [contract test](../examples/tasks/client/contract.test.ts)
calls all seven operations with the typed client. It reads back a committed
task, updates it, checks a stale revision and queries both pagination modes.
For the four POST operations it derives invalid requests from the declared
field and error variants, sends them directly over HTTP and validates the
responses against the exported schemas.

## Public task preview

The OpenAPI document lists the exact input error bodies that each route can return. A 422 for a non-object has only an `error` property. A 422 for an invalid field also identifies that field as `title` on task routes or `text` on the note route. The exporter and HTTP handlers use the same function to render these bodies. [Field contract](../src/turlo/validation/Fields.terl) · [Error renderer](../src/turlo/validation/Input.terl)

| Input to `POST /tasks/preview` | HTTP status | JSON response |
| --- | --- | --- |
| Object with a nonblank string title | 200 | Object with the trimmed title |
| Malformed JSON | 400 | `{"error":"malformed_json"}` |
| JSON value other than an object | 422 | `{"error":"expected_object"}` |
| Missing title | 422 | `{"error":"missing_field","field":"title"}` |
| Null title | 422 | `{"error":"null_field","field":"title"}` |
| Title of another JSON type | 422 | `{"error":"expected_string","field":"title"}` |
| Empty title after trimming | 422 | `{"error":"blank_field","field":"title"}` |

`make test` starts the built executable on a loopback port assigned by the OS and stops it when the test ends. The Terlan script checks the status, content type, and JSON body for each row. [Contract tests](../tests/Preview.terls)

---

Previous · [Validation and access control](validation.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Request identity and channels](request-context.md)
