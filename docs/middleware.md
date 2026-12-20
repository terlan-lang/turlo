[Documentation](REFERENCE.md) / HTTP and security

# Middleware

## Compose typed middleware

Import `turlo.routing.RouterFilters.RouterFilters` to compose filters through router
receiver methods:

```terlan
Router()
    .response_filter(response_policy)
    .get("/public", public_handler)
    .group("/api", (router) ->
        router.filter(request_policy).post("/items", create_item)
    ).
```

`request_policy` must implement `turlo.routing.Middleware.RequestFilter[Policy]`:

```terlan
impl RequestFilter for Policy {
    (policy: Policy) inspect(request: Request): MiddlewareResult ->
        if {
            policy.accepts(request) -> Continue;
            _ -> Respond(Response().json({error: "rejected"}).with_status(403))
        }.
}.
```

`response_policy` implements `ResponseFilter[Policy]`, with
`transform(request: Request, response: Response): Response`. These are ordinary
trait-constrained receiver methods. A filter without the required implementation
is rejected during checking. The router captures each supplied filter value, so
separate instances can carry different configuration.

The receiver declaration is `filter(filter: RequestFilter): Router`: the
parameter states its required trait directly, and the compiler infers the
concrete implementation. The compiler migration to this form is in progress;
the former trailing-bound declaration is scheduled for removal, not retention
as an alternative. Callers continue to write `router.filter(policy)`.

Request filters run in declaration order. The first `Respond` skips remaining
request filters and the handler. Response filters run in reverse declaration
order on both handler responses and early responses. Filters mounted inside a
group stay within that group; outer response filters also process its responses.
The underlying `std.http.Router` owns these dispatch semantics. Turlo's
`RequestFilter` and `ResponseFilter` traits provide the application composition
contract. Keep principal-producing authentication and domain authorization in
`AccessFilter`, which passes the typed actor to protected handlers.

The independent [middleware example](../examples/middleware/src/middleware/Http.terl)
uses two configured header filters and nested response filters. Run
`make test-middleware` to build and serve it, check rejection of missing trait
implementations, and verify ordering, early responses, and group isolation over
HTTP. Its two headers demonstrate filter ordering; the tasks example continues
to demonstrate bearer authentication and project authorization.

---

Previous · [Routing and signed URLs](routing.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Request contracts](requests.md)
