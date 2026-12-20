[Documentation](REFERENCE.md) / HTTP and security

# Request contracts

## Request contract

### Compose typed inputs

[Requests](../src/turlo/http/Requests.terl) combines parameters and a body into one
typed value. For example, a warehouse operation accepts a path key and
an array of product codes.

```terlan
import std.collections.List.
import turlo.http.Requests.
import turlo.http.Requests.JsonBody.
import turlo.validation.JsonRules.TextRule.
import turlo.http.Parameters.TextParameter.

type Selection = {warehouse: String, codes: List[String]}.

selection(warehouse: String, codes: List[String]): Selection ->
    {warehouse: warehouse, codes: codes}.

let input = Requests.path("warehouse", TextParameter)
    .combine(JsonBody(TextRule().list().required("codes")), selection);
```

Use `input.read(request)` to get `Ok(Selection)` or `Err(response)`.
For a routed action, `input.route(Post, "/warehouses/:warehouse", operation, save)`
passes only valid selections to `save`. Supply the success responses and
operation metadata in `operation`. Turlo derives the parameters, body and
validation responses from the same inputs. Use `input.describe(operation)`
when registering a guarded handler separately. The contract owns the
operation's parameter list and request body.

Combine as many path and query inputs as needed. Choose one body encoding
per route. Use `json` for nested JSON rules, `form` for URL-encoded fields,
or `part` and `file` for multipart submissions. Multiple body rules apply
to the same parsed body and appear under `allOf` in OpenAPI. A contract
mixing incompatible encodings returns 500 and describes the configuration
error. Missing or incorrect media types return 415. Malformed JSON and
multipart framing return 400. For uploads, configure the
[temporary directory](#receive-multipart-files) and use
`input.read_limited(request, limits)` to override the size limits.

Field failures return 422 in declaration order. Parameter and upload
errors use paths such as `path.id`, `query.id`, `form.id`, `multipart.label`
and `file.attachment`. JSON keeps its indexed paths, such as `codes.1`.
Apply `.message("required", "Choose a warehouse")` to the relevant input
to customize its display text.

For database validation, use
`DatabaseRules.bind(pool, authorized_project).read(request, input, available)`.
The application supplies the authorized scope and the checks in `available`.
Turlo runs those checks only after all sources decode successfully.
See the [inventory example](../examples/inventory/scripts/VerifyDatabaseRules.terls)
and [generated application test](../tests/Requests.terls).

### Bind path, query and form fields

Generated member and nested routes select a decoder from the model key.
The same decoder describes the key in OpenAPI. Application handlers can
use [Parameters](../src/turlo/http/Parameters.terl) directly for additional inputs.

```terlan
import turlo.http.Parameters.{PathParameter, QueryParameter, FormParameter, IntegerParameter, TextParameter}.

let id = PathParameter("id").required(request, IntegerParameter(minimum = 1));
let query = QueryParameter("q").optional(request, TextParameter);
let title = FormParameter("title").required(request, TextParameter);
```

Each field reads only its declared source. Query and URL-encoded form
fields use the last matching value. An absent optional field returns
`Ok(None)`. A present empty string still runs the decoder. Path parameters
are always required. A nonempty form body requires
`application/x-www-form-urlencoded`. Read JSON separately with
`Filters.read_input`.

Failures return a `FieldError` with the field name and a stable code.
`TextParameter` rejects empty values and preserves whitespace and leading
zeros. `IntegerParameter` distinguishes invalid integers from values below
the minimum. Implement `ParameterCodec` to give a domain type its own parser
and schema. For example, `QueryParameter("q").document(TextParameter, false)`
describes an optional query field. For forms, `document` describes a
single-field request body. See [executable examples](../tests/Parameters.terls).

### Receive multipart files

Set `TERLAN_SERVE_UPLOAD_ROOT` to a private writable directory outside the
public asset tree. With this setting Terlan spools `multipart/form-data`
requests to temporary files and removes them after dispatch. Keep the
HTTP server's `--max-body-bytes` aligned with your application budget.
The [upload example](../tests/uploads/src/uploads/Http.terl) uses an ordinary
POST route.

```terlan
import turlo.http.Multipart.
import turlo.http.Multipart.Limits.
import turlo.http.Parameters.TextParameter.

when { Ok(form) <- Limits().read(request) }
else { Err(error) -> Multipart.error_response(error) };
let title = form.required("title", TextParameter);
let attachment = form.file("attachment");
```

Both fields return typed results. A missing or repeated scalar produces
a `FieldError`. Use `form.texts(name)` and `form.files(name)` to accept
repeated values in submission order. A file and a text field can share a
name. Each accessor reads only its own kind. The filename and media type are
untrusted client metadata. Choose storage paths in application code.

The [multipart reader](../src/turlo/http/Multipart.terl) buffers a bounded body
in memory. Defaults are 8 MiB total, 4 MiB per file, 64 KiB per text field,
8 KiB per header block and 64 parts. It accepts browser form-data parts
with a quoted name, optional quoted filename and optional Content-Type.
Text must be UTF-8. File contents remain binary. A browser's empty file
selection is omitted. Preambles, epilogues and transfer encoding are
unsupported. Malformed input returns 400, over-limit requests 413,
wrong media types 415 and unavailable upload storage 503. Run
`make test-multipart test-multipart-http` for parser and socket tests.

### Validate nested JSON

Compose [typed rules](../src/turlo/validation/JsonRules.terl) from the value outwards.
For an order with an array of lines, the application supplies the fields
and the function that builds its domain value.

```terlan
import turlo.validation.JsonRules.{TextRule, IntegerRule}.

type Line = {sku: String, count: Int}.

line(sku: String, count: Int): Line -> {sku: sku, count: count}.

let lines = TextRule().required("sku")
    .combine(IntegerRule(1).required("count"), line)
    .list().required("lines");
```

Use `lines.input()` in a `JsonEndpoint` to pass a `List[Line]` to its
action. Use `lines.read(body)` for parsed JSON and `lines.schema()` for
OpenAPI 3.1. Only declared values reach the action. Extra properties are
ignored. Empty arrays are valid. The endpoint returns 400 for malformed
JSON and 422 for violations, in array and field order. Paths use dots
and zero-based indexes, for example `lines.1.count`. A root error uses
`$`. See the [endpoint test](../tests/JsonRules.terls).

- `TextRule().nullable().optional("note")` distinguishes omission
  (`None`), explicit null (`Some(None)`) and text (`Some(Some(text))`).
- `TextRule().required_if("address", "mode", "ship")` checks the
  sibling in the current object. Supplied addresses are always validated.
  Chain `.message("required", "Enter a delivery address")` to add display
  text while preserving the field path and code.
- Apply `.check(PublicTitle, "The title system is reserved")` to a text
  rule before selecting the field to reuse an application `ValueRule`.
  The description is exported with the schema. Application logic runs
  during validation only. See the [middleware example](../examples/middleware/scripts/CheckValidation.terls).

### Validate against stored values

After authorizing the scope and decoding the input, use
[DatabaseRules](../src/turlo/validation/DatabaseRules.terl) with a pool or the current
transaction connection. The selection comes from the generated model.
The caller supplies the business rule and an authorized project.

```terlan
import turlo.validation.DatabaseRules.
import turlo.validation.DatabaseRules.Candidates.

DatabaseRules.bind(connection, project)
    .exists("warehouse", draft.warehouse, Warehouse.field_depot().values())
    .unique("code", draft.code, Product.field_code().values())
    .finish(draft)
```

Each check runs when called. Use `DatabaseRules.error_response(reason)`
on failure. A rejected field returns 422 with a stable code and optional
message. A database failure stops subsequent queries and returns a generic
503. Keep the database's unique and foreign key constraints in place.
Another transaction can change the data after a check succeeds.

Existence and uniqueness checks use exact equality by default. Call
`ignore_case()` on a text selection to compare both sides with PostgreSQL
`lower`. Percent and underscore remain literal. For example, check a batch
of imported product codes against one authorized warehouse.

```terlan
let stocked = Product.field_code().values([Product.by_warehouse(depot)]).ignore_case();
DatabaseRules.bind(connection, project)
    .exists_each("lines", codes, stocked, "sku", "Unknown product")
    .finish(codes)
```

The ORM returns missing positions in input order. Two missing entries
with the same code produce separate errors such as `lines.1.sku` and
`lines.4.sku`. The whole batch uses one statement. An empty list skips SQL.
Use `exists` with the same selection for one code.

For a warehouse rename, exclude the current warehouse from the selection.

```terlan
let others = Warehouse.field_depot().not_equal_to(current.key.depot);
let labels = Warehouse.field_label().values([others]).ignore_case();

DatabaseRules.bind(connection, current.key.tenant)
    .unique("label", draft.label, labels, "Name already in use")
    .finish(draft)
```

Use the authorized record's key for the exclusion. Both `unique` and
`unique_each` accept the same folded selection. For concurrent writes,
enforce the same rule with a unique index on the scope and the lowercased
column. Validation alone cannot reserve a name.

Pass typed filters to `values([...])` to restrict either rule. Filters
combine with AND. Use `or_where` inside a filter for grouped alternatives.
The bound scope still applies to the entire group. See the
[database validation tests](../examples/inventory/scripts/VerifyDatabaseRules.terls).

For arrays, pass the values in input order. This example validates every
line in one query and reports paths such as `lines.2.sku`.

```terlan
let products = Product.field_code().values([Product.by_warehouse("main")]);
DatabaseRules.bind(connection, project)
    .exists_each("lines", [line.sku | line <- lines], products, "sku", "Unknown product")
    .finish(lines)
```

`unique_each` checks each value against storage. Duplicate input values
retain their positions and do not conflict with each other. Empty lists
skip the query. The checks compare PostgreSQL's JSON representation of
the selected column to the submitted JSON value. SQL NULL never matches.
Use scalar keys in their stored representation. For large selections,
check query plans since conversion to JSON can limit index use.
See the [PostgreSQL checks](../examples/inventory/scripts/VerifyDatabaseRules.terls)
and run `make test-validation-db`.

---

Previous · [Middleware](middleware.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Validation and access control](validation.md)
