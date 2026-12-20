[Documentation](REFERENCE.md) / Getting started

# Framework API

## Framework API reference

Turlo ships as one framework. Each module belongs to a namespace for the
feature it implements. All core namespaces use the same `turlo` dependency.

| Namespace | What belongs here |
| --- | --- |
| [`turlo.foundation`](../src/turlo/foundation) | Application bootstrap, extensions, services and resource lifetimes |
| [`turlo.http`](../src/turlo/http) | Requests, replies, parameters, uploads, OpenAPI and the HTTP client |
| [`turlo.routing`](../src/turlo/routing) | Routes, resources, middleware, signed links and rate limits |
| [`turlo.validation`](../src/turlo/validation) | Field rules, JSON decoding and scoped database checks |
| [`turlo.auth`](../src/turlo/auth) | Identity, sessions, account recovery and policies |
| [`turlo.database`](../src/turlo/database) | Schema definitions, PostgreSQL sessions and cursor streams |
| [`turlo.orm`](../src/turlo/orm) | Records, queries, relationships, pagination, factories and seeders |
| [`turlo.cache`](../src/turlo/cache) | Shared PostgreSQL cache entries, leases and feature decisions |
| [`turlo.live`](../src/turlo/live) | Endpoint functions, live views and their event subscriptions |
| [`turlo.events`](../src/turlo/events) | Event dispatch, broadcast topics, rooms and replay |
| [`turlo.queue`](../src/turlo/queue) | Work queues and PostgreSQL jobs |
| [`turlo.scheduling`](../src/turlo/scheduling) | Scheduled runs and durable coordination |
| [`turlo.workflows`](../src/turlo/workflows) | Workflow definitions and durable checkpoints |
| [`turlo.runtime`](../src/turlo/runtime) | Deadlines, concurrent tasks, processes and streams |
| [`turlo.console`](../src/turlo/console) | Commands, discovery and deployment checks |
| [`turlo.observability`](../src/turlo/observability) | Tracing and request diagnostics |
| [`turlo.testing`](../src/turlo/testing) | HTTP clients for tests, event fakes and database isolation |

When upgrading from the flat layout, update application imports and
regenerate bindings with the matching generator. For example,
`turlo.Queries` becomes `turlo.orm.Queries` and `turlo.Responses` becomes
`turlo.http.Responses`. Imports can still group modules in the same
namespace, as in `import turlo.http.{Requests, Responses}.`

Use constructors for new values and receiver methods to configure them.
The type of the projection determines the reply type.

```terlan
import turlo.http.Responses.{Reply, CountedReply}.
import turlo.orm.Pagination.Pagination.

let created = Reply(fields, "Created", 201);
let listing = CountedReply(fields, Pagination());
```

The specialized reply names are aliases. They share the same `respond`,
`schema`, and `document` methods. See [typed responses](responses.md#typed-responses)
for the complete list.

Run `make docs` from the Turlo checkout and open `_build/docs/README.md`.
The index links the Markdown reference and source for each module, including
optional packages. The Markdown shows generic parameters and argument defaults, marks private
struct fields with `#`, and includes individual constructor, trait and
implementation member contracts. Use `_build/docs/model.json` for the raw
compiler model, which omits some of these details.

| Area | Source and usage contracts |
| --- | --- |
| Requests and routing | [Routes](../src/turlo/routing/Routes.terl), [Middleware](../src/turlo/routing/Middleware.terl), [Router filters](../src/turlo/routing/RouterFilters.terl), [Test client](../src/turlo/testing/TestClient.terl) |
| Identity and admission | [Typed users](../src/turlo/auth/Identity.terl), [Policies](../src/turlo/auth/Auth.terl), [Recovery](../src/turlo/auth/Recovery.terl), [Browser sessions](../src/turlo/auth/Browser.terl), [Filters](../src/turlo/routing/Filters.terl), [Quotas](../src/turlo/routing/RateLimits.terl) |
| Input and responses | [Requests](../src/turlo/http/Requests.terl), [Responses](../src/turlo/http/Responses.terl), [Endpoints](../src/turlo/http/Endpoints.terl), [Input](../src/turlo/validation/Input.terl), [Fields](../src/turlo/validation/Fields.terl), [Validation](../src/turlo/validation/Validation.terl), [Output](../src/turlo/http/Output.terl), [Problems](../src/turlo/http/Problems.terl), [OpenAPI](../src/turlo/http/OpenApi.terl) |
| Data | [Queries](../src/turlo/orm/Queries.terl), [Read models](../src/turlo/orm/ReadModels.terl), [Pagination](../src/turlo/orm/Pagination.terl), [Records](../src/turlo/orm/Records.terl), [Retrieval](../src/turlo/orm/Retrieval.terl), [Having](../src/turlo/orm/Having.terl), [Derived](../src/turlo/orm/Derived.terl), [Join conditions](../src/turlo/orm/JoinConditions.terl), [Factories](../src/turlo/orm/Factories.terl) |
| Model resources | [Registration](../src/turlo/routing/Resources.terl), [Scoped access](../src/turlo/auth/Members.terl), [Write requests](../src/turlo/http/WriteRequests.terl), [PostgreSQL sessions](../src/turlo/database/PostgresSessions.terl) |
| Local work | [Deadlines](../src/turlo/runtime/Work.terl), [Services](../src/turlo/foundation/Services.terl), [Rooms](../src/turlo/events/Rooms.terl) |
| Operations | [Bounded processes](operations.md#run-a-bounded-command), [HTTP client](operations.md#call-a-configured-http-service), [Streaming](operations.md#consume-live-output), [Trace origins](../src/turlo/observability/Tracing.terl), [Task trace inspection](traces.md#inspect-a-task-trace) |
| Live delivery | [Live records](../src/turlo/live/Live.terl), [Endpoint Functions](../src/turlo/live/EndpointFunctions.terl), [Broadcast topics](../src/turlo/events/Broadcast.terl), [Authorized updates](../examples/middleware/src/middleware/Updates.terl) |
| Durable work | [Queue](../src/turlo/queue/Queue.terl), [Scheduling](../src/turlo/scheduling/Scheduling.terl), [Workflows](../src/turlo/workflows/Workflows.terl) |
| Shared state | [Named caches, leases and feature flags](cache.md#share-cache-entries-and-feature-decisions) |
| Files | [Named disks, streaming and temporary access](storage.md#stream-files-on-named-disks) |

`make check` includes the [documentation check](../scripts/CheckDocs.terls).
Document each declaration immediately above its signature using a Terlan
documentation comment. Include the inputs, result, failure conditions and
any caller obligations that matter for correct use. Document individual trait
methods and constructor forms inside their blocks as well.

---

Previous · [Application structure](structure.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Inventory and task examples](examples.md)
