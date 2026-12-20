[Documentation](REFERENCE.md) / HTTP and security

# Validation and access control

## Prepare a draft for a project

`POST /projects/:project/tasks/draft` authenticates one service account using a bearer token. The server holds the token's lowercase SHA-256 digest and the project that account can edit. The project grant comes from server configuration. [Application policy](../examples/tasks/src/tasks/Access.terl) · [Bearer verification](../src/turlo/auth/Auth.terl)

For a local run, generate a token and configure the server in the same shell:

```sh
token=$(openssl rand -hex 32)
export TURLO_TASK_TOKEN_SHA256=$(printf '%s' "$token" | openssl dgst -sha256 -r | cut -d' ' -f1)
export TURLO_TASK_PROJECT=alpha
make serve
```

A client holding that token can send the following request (set `token` in the client shell). Use HTTPS when sending bearer credentials outside the loopback example. [Bearer token transport](https://www.rfc-editor.org/rfc/rfc6750#section-5.3)

```sh
curl -i http://127.0.0.1:8080/projects/alpha/tasks/draft \
  -H "Authorization: Bearer $token" \
  -H 'Content-Type: application/json' \
  -d '{"title":"  first task  "}'
```

| Condition | HTTP result |
| --- | --- |
| Account configuration missing | 503, `auth_unavailable` |
| Missing or invalid credentials | 401, `unauthenticated`, with a `WWW-Authenticate: Bearer` challenge |
| Authenticated account requests a different project | 403, `forbidden` |
| Authorized request with invalid input | Same 400 and 422 mappings as the public preview |
| Authorized request with a valid title | 200, e.g. `{"project":"alpha","title":"first task"}` |

The draft route returns a transient preview.

## Reusable validation rules

`turlo.validation.Validation` checks decoded values through `ValueRule[Rule, Value]`.
Rules return stable error codes and can run without HTTP or JSON. Build an
immutable result with receiver methods:

```terlan
Validation()
    .check("title", submission.title, Nonblank)
    .check("title", submission.title, PublicTitle)
    .check("text", submission.text, Nonblank)
    .finish(submission)
```

`finish` returns the original typed value or a `Validation` containing ordered
`FieldError {field, code}` values. Checks accumulate errors in declaration order;
earlier accumulator values remain unchanged. `Nonblank` uses Unicode whitespace
rules. Applications implement `ValueRule` for domain rules such as `PublicTitle`.

A `JsonFilter` can map the failed result to `InvalidFields(validation)`.
The existing input renderer returns HTTP 422 with
`{"error":"invalid_fields","errors":[{"field":"title","code":"reserved"}]}`.
JSON property order is unspecified; error-array order is preserved. Decoding still
distinguishes malformed JSON (400), missing, null and incorrectly typed fields
(422), and stops at the first decoding error. Domain checks accumulate after
decoding succeeds. Existing single-field `NonblankText` responses stay unchanged.

The middleware example serves `POST /verbs/submissions` with `title` and `text`.
[Domain rules and decoder](../examples/middleware/src/middleware/Submissions.terl) ·
[Direct and HTTP checks](../examples/middleware/scripts/CheckValidation.terls)

For OpenAPI, `Validation.error_schema()` describes the shared error envelope.
`Input.required_text_responses(["title", "text"])` combines malformed JSON,
the exact required-text decoding errors, and structured validation errors into
400/422 response declarations. Custom field names and rule codes remain strings;
application predicates are documented by the application. The submission route
shares its required string fields between request and success schemas.
`make test-openapi` checks this contract through the mounted route export.

## Protected JSON handlers

The [project policy](../examples/tasks/src/tasks/Access.terl) receives a typed
editor and carries the target project. The guard checks it after identification.

```terlan
Principal[ProjectEditor](actor = editor).check(EditProject(target = request.param("project"))).
```

`AccessFilter.permits` now returns `Result[Bool, Error]`. Existing filters
that returned a Boolean can wrap their decision in `Ok(...)`. The framework
only proceeds on `Ok(true)`. A denial produces 403. A failed policy lookup
produces 503 without exposing the underlying error. See the [policy test](../tests/PolicyTest.terl).

The access filter and OpenAPI exporter share the 401 and 403 declarations. The 401 declaration sets the bearer challenge in the live response and the exported header schema. Each protected route can return `auth_unavailable` with status 503, and task creation also declares `storage_unavailable` for that status. [Bearer problems](../src/turlo/auth/Auth.terl) · [Task contracts](../examples/tasks/src/tasks/Contracts.terl)

The three protected POST routes use `contract.protected_route(Post, path, access, action)`.
Internally [protected_json](../src/turlo/routing/Filters.terl) accepts an
`AccessFilter[Guard, Actor]` and a `JsonFilter[Decoder, Value]`. The guard
supplies the actor and the contract supplies a `JsonInput[Value]` decoder.
The action receives both typed values and returns a success body or a
`JsonProblem`.

`POST /projects/:project/notes/preview` reuses `ProjectAccess` with `JsonInput[NoteDraft]`. A note requires a nonblank `text` field and preserves whitespace. An unauthenticated caller gets 401 and a caller targeting another project gets 403, even when the body contains malformed JSON. After authorization, malformed JSON gets 400 and invalid fields get 422. [Note handler](../examples/tasks/src/tasks/Notes.terl)

### Name model abilities

Bind the current model to each [policy](../src/turlo/auth/Auth.terl) and use the
authenticated actor to build a request-local [gate](../src/turlo/auth/Abilities.terl).
Each `define` returns a new gate. The [document example](../tests/Abilities.terls)
uses the same rules for route authorization and the client's action list.

```terlan
let gate = Gate(actor)
    .define("view", Read)
    .define("edit", Edit(document = document));
when { Ok(_) <- gate.authorize("view") } else { Err(response) -> response };
when { Ok(actions) <- gate.actions() } else { _ -> Response.text("Unavailable", 503) };
Response().json({actions: actions}).
```

Use `gate.can("edit")` inside a domain operation to distinguish denial from
a provider error. `authorize` returns 403 for a denial or unknown name and
503 for a failed decision. Blank, padded or repeated names invalidate the
gate. `actions()` lists granted names in registration order and propagates
any error. Recheck permissions on every operation. Run `make test-abilities`.

## Limit task previews

Set `TURLO_PREVIEW_PER_MINUTE` to a positive integer and apply the database
migrations to limit `POST /tasks/preview`. Without the setting, the preview
route continues to work without PostgreSQL. The [preview filter](../examples/tasks/src/tasks/Throttle.terl)
runs before input validation. All callers share the `tasks.preview` bucket
across servers using the same database. Project routes have a separate scope.

The first request opens a 60-second window. Requests beyond the allowance
receive [HTTP 429](https://www.rfc-editor.org/rfc/rfc6585.html#section-4)
and a [Retry-After](https://www.rfc-editor.org/rfc/rfc9110.html#section-10.2.3)
delay rounded up to whole seconds. Rejected requests do not extend the window.
Invalid configuration or a failed counter returns 503 while limiting is enabled.

Use `Limit(requests = 10, seconds = 60).check(store, key)` inside a request
filter. An [atomic counter](../src/turlo/routing/RateLimits.terl) returns zero to admit a
request or a positive delay to reject it. Choose a stable server-controlled
key for each quota. To share a quota across processes, install the
[quota table](../examples/tasks/db/migrations/20261213000003_rate_limits.sql)
and pass [PostgresCounter](../src/turlo/routing/PostgresQuotas.terl) with the current
actor's PostgreSQL pool, for example
`limit.check(PostgresCounter(pool = pool), "tasks.preview")`.
One ORM upsert charges the bucket and returns its updated count and remaining
seconds. The window starts at statement receipt and stays fixed until expiry,
even when another request holds the row lock. A per-account implementation should plan for inactive key cleanup.

Run `make test-policy` for policy and counter checks, or `make test-quota-db`
for concurrent requests through two servers and one disposable database.

---

Previous · [Request contracts](requests.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Responses and OpenAPI](responses.md)
