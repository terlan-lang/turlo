[Documentation](REFERENCE.md) / Database and models

# Database records and pagination

## How Turlo maps database rows

Turlo supports a data mapper pattern. The framework supplies immutable records,
query composition, pagination and explicit relationship loading.
[Generated mappers](models.md#generate-a-scoped-postgresql-model) provide scoped lookup,
row decoding and optional writes from a schema snapshot. Applications still
supply custom queries and relationship providers.

In the tasks example, [TaskRow](../examples/tasks/src/tasks/TaskRow.terl)
generates a task snapshot with a project-scoped key and revision.
These expressions show where an application requests database work.

| Expression | Result on success |
| --- | --- |
| `TaskRow.bind(pool, "alpha").find(1)` | An optional task snapshot |
| `task.update(TaskRowChange().set_title("New title"), records)` | A new snapshot if the stored revision still matches |
| `task.related(activity)` | Activity for that task and project |
| `related_many(keys, activity)` | One activity list per input key, in input order |

Here `task` is the loaded value after matching `Ok(Some(task))`. Reading
`task.value.title` uses that snapshot without issuing a query. See the
[live record tests](../examples/tasks/scripts/VerifyRecords.terls) for stale
writes and batched reads across project boundaries.

## Decode pagination before querying

`Pagination(default_size = 20, max_size = 100).read(request)` reads one-based
`page` and `per_page` query parameters and returns `Result[Page, PaginationError]`.
A validated page exposes `number()`, `limit()`, and `offset()` for explicit
persistence calls. Query decoding and repeated-parameter handling use
`Request.query`: the last decoded value wins.

Missing parameters use page 1 and the configured default size. Invalid integers,
nonpositive values, excessive sizes, and offset overflow return `InvalidPage`.
`Pagination.error_response(error)` maps these to 422 with an
`invalid_pagination` code and field name. Invalid application limits return
`InvalidPaginationConfiguration`, mapped to 500 without configuration details.

Use the validated limit and offset as bound SQL parameters and specify a stable,
unique ordering in the query. Changes between requests can shift offset-based
pages. Use cursor pagination below when clients need to resume from a known ID.

After reading rows and a total from one consistent snapshot, call
`page.result(items, total)`. This returns `Result[PageResult[T], InvalidPageResult]`.
The immutable result's `body()` supplies `data`, `page`, `per_page`, `total`,
`last_page`, and `has_more`, ready for `Response().json(...)`. It rejects negative
totals and row counts that disagree with the requested window. An empty dataset
has last page 1; requests beyond the last page retain their requested page number
and return an empty list. Last-page arithmetic avoids overflowing the integer
range. Run `make test-pagination` for decoding, counted results, arithmetic
boundaries, inconsistent counts, and routed response checks.

The tasks example exposes `GET /projects/:project/tasks?page=2&per_page=20`.
It uses the same bearer and project policy as task creation. `Filters.authorize`
returns the typed principal or an HTTP rejection before pagination is decoded;
`protected_json` now reuses that step for body-bearing requests.

## Compose a scoped query

`turlo.orm.Queries.Query[Scope, Predicate, Order]` holds a scope, an ordered list of
predicates, and an ordering. Each `filter` adds a condition and `order_by`
replaces the ordering. Both return new values. Only `fetch` calls the supplied
`QueryProvider`. The provider translates the application's typed predicates
and ordering into storage operations.

```terlan
let base = Store.tasks(editor.project);
let selection = base.filter(TaskRow.contains_title("review")).order_by(TaskRowDescending);
let result = selection.fetch(page, Store.reader(Some(database_url)));
```

The tasks listing accepts `?title=review&sort=-id&per_page=10`. Title matching
uses case-sensitive literal substrings, including percent signs and underscores.
Sort by ascending ID with `id` (the default) or descending ID with `-id`.
Other sort values return 422 with `invalid_sort`. Authorization precedes
query validation. As with pagination, the last decoded parameter wins.

The injected `ReadTasks.counted` method accepts a `TaskQuery` scoped to the authorized
project and a validated `Page`. PostgreSQL binds the project, all title terms,
limit, and offset separately. The generated mapper returns rows and the total
from one SQL statement. The handler validates `{data, total}`
through `page.result(...)` and returns its counted body. Inconsistent injected
results map to the existing storage-unavailable 503 response. OpenAPI describes the query
parameters, typed response fields, and authentication, validation, and storage
errors. The success descriptor is shared by the handler and exporter.

`make test-queries` checks immutable composition and provider dispatch.
`make test-client` includes injected-reader checks. `make test-db` additionally
runs [real PostgreSQL pagination checks](../examples/tasks/scripts/VerifyPagination.terls),
including project isolation and a routed read through `TestClient`.
The served HTTP checks also verify page windows against out-of-order fixture IDs,
cross-project isolation, default settings, repeated and encoded query values,
integer boundaries, and missing/invalid configuration.

## Resume a listing by task ID

For integer keys the generator supplies `seek(cursor)`. It fetches up to
`cursor.fetch_limit()` scoped records, including one lookahead row.
The [task store](../examples/tasks/src/tasks/Store.terl) projects those records
to the list response before `cursor.window` checks the order and determines
the next key. The boundary row can disappear between requests.

```terlan
TaskRow.bind(connection, project).query()
    .filter(TaskRow.contains_title("review"))
    .order_by(TaskRowDescending).seek(cursor)
```

Start with `GET /projects/alpha/tasks?cursor=start&per_page=2&sort=-id`.
The response contains `data`, `per_page`, and `next_cursor`. If the last
returned task has ID 450 and another row exists, request
`?cursor=450&per_page=2&sort=-id` next. Stop when `next_cursor` is null.
Keep the same project, title filter and sort order throughout traversal.
The cursor is a positive decimal ID. Every request authorizes the project
independently. Combining `cursor` with `page` returns 422.

`Pagination().cursor(request)` validates the page size and exclusive boundary.
The injected `ReadTasks.seek` method reads up to `cursor.fetch_limit()` rows
in a single query. It uses IDs above the boundary for ascending order and below
it for descending order. `cursor.window(items, task_id, descending)` checks
strict ordering, removes the extra row and returns a continuation only when
that row exists. A deleted boundary row still works. Inserts behind the
boundary are skipped and new matching rows ahead of it may appear. Requests
do not share a database snapshot.

## Load immutable records and update explicitly

`turlo.orm.Records.Loaded[Key, Value]` holds a key, a value, and a revision. Reading its
fields performs no database work. `record.update(change, provider)` accepts an
`UpdateProvider` trait implementation and returns a new loaded value on success;
the original record remains unchanged. Revisions must be positive and leave room
for the next integer revision. Providers must compare the expected revision and
apply the change atomically.

Bind the generated task mapper to a project before reading or editing a title.

```terlan
let records = TaskRow.bind(connection, "alpha");
case records.find(task_id) {
    Ok(Some(task)) -> task.update(TaskRowChange().set_title("Revised title"), records);
    Ok(None) -> Err(MissingRecord);
    Err(error) -> Err(error)
}
```

The PostgreSQL update binds the key, expected revision, and title separately. It
increments the revision only when the expected revision matches. `RevisionConflict`
reports a stale copy, `MissingRecord` reports an absent project-scoped key, and
storage failures retain their typed `Error`. Decoding occurs inside the transaction
so a decoding failure rolls the write back. The added migration initializes
existing tasks at revision 1.

The task resource exposes `GET /projects/:project/tasks/:id` and
`PATCH /projects/:project/tasks/:id`. Both authorize the project first. GET returns
`{id, project, title, revision}`; PATCH accepts `{title, revision}`, trims and
validates the title, and requires a positive revision below the maximum integer.
Successful edits return the updated record and its new revision. A stale revision
returns 409 `revision_conflict`; a missing project-scoped task returns 404
`task_not_found`. Storage errors return 503 without disclosing database details.
Clients can reload the record after a conflict and decide whether to retry.

`tasks.Resource.routes(access, provider)` accepts a `TaskResource` trait provider
for isolated tests. The application supplies a lazy PostgreSQL `Session`. The route declarations
also supply the OpenAPI contract. `make test-client` includes injected resource
checks, while `make test-db` exercises detail and edit requests through both the
served HTTP transport and the in-process application client.

`make test-records` checks trait dispatch, immutable values, failure propagation,
and revision bounds. `make test-db` also runs the
[loaded-record regression](../examples/tasks/scripts/VerifyRecords.terls), which loads
two copies, rejects a stale write after the first succeeds, checks the stored
value, performs a fresh update, and verifies project isolation and missing keys.

## Load related data explicitly

Call `record.related(provider)` to read related data by key. A
`Relationship[Provider, Key, Related]` implementation chooses the result
shape, such as `Option[Owner]` or `List[Activity]`. Each call returns
`Result[Related, Error]`. The record keeps its original value and revision.

With an existing PostgreSQL pool and a loaded task, the tasks application reads
activity recorded by the worker in event ID order.

```terlan
let activity = TaskActivity(pool = pool);
let events = task.related(activity);
```

The provider binds both project and task ID. A task with only pending events
has an empty activity list. The query reads current activity independently of
the task's revision.

For a page of tasks, import `turlo.orm.Records.related_many` and pass their keys
together. The following example uses the rows in a `TaskPage`.

```terlan
let keys = [{project: task.project, id: task.id} | task <- page.data];
let groups = related_many(keys, activity);
```

The task provider sends the keys as one bound JSON array in a single PostgreSQL
query. Each input position gets its own list of events, including repeated keys
and empty lists for tasks with no visible activity. The framework skips the
provider for empty input and rejects a different number of results than keys.
Implement `BatchRelationship[Provider, Key, Related]` to provide this operation
for another relationship. The provider owns ordering within each group.
For a custom PostgreSQL join, `turlo.orm.PostgresRelationships.grouped(rows, count, decode)`
assembles these lists. Select the one-based ordinality as `__slot` and order by
descending slot and reverse child order. Invalid slots and decoding failures
return errors. See [task activity](../examples/tasks/src/tasks/Activity.terl).

---

Previous · [Model fields and codecs](fields.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Typed SQL and schema verification](sql.md)
