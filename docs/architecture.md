[Documentation](REFERENCE.md) / Application architecture

# Application design

## Compose application settings and services

The [middleware application](../examples/middleware/src/middleware/Http.terl) uses
the same startup boundary as the tasks application:

1. `Configuration.from_environment` validates the immutable environment snapshot
   supplied at admission. Its `Settings` value retains typed configuration errors.
2. `Application(settings)` owns those settings. Receiver methods accept narrow
   service traits, such as `greet(request, source: GreetingSource)`.
3. `application.routes(source)` captures the settings and concrete service in
   endpoint callbacks. `application.router(source)` mounts them with filters.
4. `configure_router(environment)` selects production services once per admitted
   application generation. `router()` supplies the same route declarations for
   offline discovery, using deterministic defaults.

```terlan
let application = Application(settings = Configuration.from_environment(environment));
let service = PrefixGreeting(prefix = "Hello");
application.router(service).
```

`GET /greet/Ada` returns the configured application name and `Hello, Ada`.
`TURLO_APPLICATION_NAME` defaults to `middleware`; surrounding whitespace is
trimmed. A blank configured name returns `503 configuration_unavailable` from
the greeting endpoint, while `/public` remains available.

Settings and these immutable service values live with the composed router.
Each request supplies its own data and identity. Handlers do not reread the
environment or obtain domain services from request context. Tests can construct
two applications with different settings, pass different implementations of
`GreetingSource`, and invoke the captured route handlers independently.
Actor-owned resources such as PostgreSQL pools still need explicit ownership;
this pattern does not make an actor-local handle shareable across requests.

Run `make test-middleware-composition` for isolated settings/service tests and
served startup checks with absent, configured, and invalid application names.
The [isolated test](../examples/middleware/scripts/CheckComposition.terls) includes
a fake service that is independent of the production implementation.

---

Previous · [Plugins](plugins.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Optional services](services.md)
