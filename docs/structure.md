[Documentation](REFERENCE.md) / Getting started

# Application structure

## Recommended application structure

Start with the generated router. As the application grows, separate the parts
that change independently. The [tasks application](../examples/tasks) shows one
way to organize them.

| Location | Responsibility and lifetime |
| --- | --- |
| [Configuration.terl](../examples/tasks/src/tasks/Configuration.terl) | Validate the environment once per application generation. Capture immutable settings in the router. |
| [Http.terl](../examples/tasks/src/tasks/Http.terl) | Compose services in `configure_router(environment)`. Keep `router()` usable offline with the same routes and no live dependencies. |
| [Access.terl](../examples/tasks/src/tasks/Access.terl) | Identify the caller and authorize the requested project on each request. |
| [Contracts.terl](../examples/tasks/src/tasks/Contracts.terl) | Share field rules and response descriptions between handlers and OpenAPI export. |
| [Store.terl](../examples/tasks/src/tasks/Store.terl) | Implement reads and writes. Keep connections and transactions with their owning actor. |
| [db/migrations](../examples/tasks/db/migrations) | Version schema changes and apply them separately from HTTP startup. |

Follow `POST /projects/:project/tasks` through the application.

1. The named route captures a guard and a `CreateTask` function. The request
   supplies the selected project, credentials and body.
2. [protected_json](../src/turlo/routing/Filters.terl) authorizes the project before
   decoding the body. Either failure returns immediately without a write.
3. The action receives a `ProjectEditor` and a validated `TaskDraft`. Pass
   the authorized project and trimmed title to the writer. Tests can supply
   a fake writer without opening a database connection.
4. Map the writer's result to the creation response or a storage error.
   The route's description callback lets `openapi()` describe this endpoint
   without executing the action.

Use [receiver methods with service traits](architecture.md#compose-application-settings-and-services)
when several operations share a dependency. Handlers can also use
`std.http.Request`, `Response` and `Router` directly. Keep request identity
and mutable work local to the request.

---

Previous · [CLI and deployment](installation.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Framework API](api.md)
