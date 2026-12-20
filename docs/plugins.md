[Documentation](REFERENCE.md) / Application architecture

# Plugins

## Install a package explicitly

In a newly generated PostgreSQL app, declare the dependency in `terlan.toml`
and edit [Plugins.terl](../templates/api/Plugins.terl.in) under the application
namespace. For the example status package, add its import and update the
existing function.

```terlan
import status_extension.Status.StatusPage.

pub packages(): Packages -> Packages().add(StatusPage).
```

That registration supplies the HTTP route, middleware, command, configuration
check and migration. After `turlo build`, try `STATUS_LABEL=nightly turlo command status:show`
or `turlo route list --json`. The compiled application accepts the same
command names directly. Keep plugin registration free of I/O. Resource
generation owns `Mounted.terl` and leaves `Plugins.terl` alone.

The generated bootstrap resolves the declarations for each boot, checks the
combined routes and installs commands, lifecycle hooks, middleware, channels
and the PostgreSQL seed command. Access the resolved registry through
`services.plugins` for features, logging and background work. Each plugin
receives only its declared keys. Route discovery and OpenAPI export use
defaults and skip startup hooks. Existing applications can retain their own
bootstrap and use the explicit registration API below.

Declare an optional dependency under `[dependencies]` and import its provider.
The [status extension](../examples/status-extension/src/status_extension/Status.terl)
implements `turlo.foundation.Extensions.Extension` with one declaration.

```terlan
Package("status").setting("STATUS_LABEL", "ready").routes(routes).command("status:show", show)
    .response_filter(FreshStatus).on(Configured, check_label)
    .migration("status_history", [Table("status_history").identity().text("label")])
```

Select the dependency with `Packages().add(StatusPage).resolve(environment)`.
Resolve the list once
per startup. Each package receives only its declared keys. An explicitly
supplied empty string overrides a default. The provider chooses how to
validate or interpret its settings. Keep registration free of I/O.

Use `registry.mount(base_routes)` when assembling the application's routes
and `registry.install(plan)` to attach commands, middleware, channels and lifecycle hooks to the bootstrap.
Use `registry.commands(plan)` only when intentionally installing commands alone.
Resolution rejects duplicate package names, settings, commands, migrations,
route names and identical method/path pairs. Mounting checks the application's
routes too. The bootstrap checks command conflicts before provisioning.
Parameterized paths with different parameter names still require review.

From `examples/providers`, inspect the registered command and stage the
package's migration in a review directory.

```sh
STATUS_LABEL=testing ../../bin/turlo command status:show
../../bin/turlo command release:check 0.1.0
../../bin/turlo migrate generate status_history --package db/migrations
../../bin/turlo migrate validate db/migrations
```

Registration leaves the database and migration directory untouched.
`migrate generate` asks the registry for the named schema, validates the
combined history and refuses an existing migration with that name.
Review and commit the SQL before running `turlo migrate` in the PostgreSQL
application. `identity()` already declares the primary key. Calling
`primary()` on the same plan fails schema rendering.

Run `make test-extensions` for registration and publication checks and
`make test-extensions-db` for the PostgreSQL application check.

### Register channels and listeners

The [project extension](../examples/middleware/src/middleware/Updates.terl)
uses the same request filter and typed protocol as a directly mounted topic.

```terlan
Package("updates")
    .channel("/updates/alpha", alpha, guard, ProjectUpdates(project = "alpha"))
    .channel("/updates/beta", beta, guard, ProjectUpdates(project = "beta"))
```

Each prefix reserves GET paths ending in `/events` and `/socket`. Choose
a literal absolute path without trailing slashes, parameters or dot segments.
Use a unique server-selected topic per registration. The registry checks
topics, prefixes, positive limits and collisions with ordinary GET routes.
Boot repeats the checks against the final route set before starting plugins.
A conflict returns `InvalidChannel`. The guard runs on each connection and
must check publishing rights for WebSockets. See the
[consumer](../examples/middleware/src/middleware/Http.terl) for startup wiring.

For typed application events, let an extension supply its own dispatcher.
The [listener contract](../tests/Events.terls) combines synchronous delivery
with a queue handoff.

```terlan
registrations(audit: Audit): Dispatcher[Packed] ->
    Dispatcher[Packed]().listen(audit).queued(Shipping(path = audit.path)).
```

Use `let services = Packages().listeners(audit, registrations);` and
boot the plan returned by `services.bootstrap(environment)`.
Deliver with `app.services.value.dispatch(Packed(code = "1"))`.
Each `.listeners(provider, register)` installs the provider's package
and appends its listeners for the same event type. Register multiple listeners
from one provider in a single callback. Keep callbacks free of I/O.
Dispatch runs in registration order and stops at the first error.
Use `.map` to append application listeners or retain the dispatcher in a
named service record. Each application owns its registrations.

### Register jobs and schedules

An extension can register a `JobHandler` and a `ScheduleHandler` alongside
its other declarations. Both callbacks receive the worker's transaction.

```terlan
Package("shipping")
    .job("orders", "ship", 2, fulfillment)
    .schedule(Schedule().hourly_at("report", 5), report)
```

The [job example](../tests/Jobs.terls) selects handlers by the exact queue,
kind and positive version. Multiple versions can coexist during a rollout.
The [scheduler example](../tests/Scheduler.terls) uses the existing UTC
calendar rules. Hourly minute 5 means 00:05, 01:05 and so on.
Pass the rule result directly so invalid declarations fail startup.

Use [Background](../src/turlo/foundation/Background.terl) for application
additions. Resolve them together with the packages before starting work.

```terlan
let local = Background().job("orders", "audit", 1, audit);
let packages = Packages().add(shipping);
when {
    Ok(registry) <- packages.resolve(environment, local);
    Ok(consumer) <- registry.background.consumer(jobs, policy)
} else { Err(reason) -> Err(reason) };
worker.once(consumer, budget)
```

With a typed service plan, use `services.bootstrap(environment, routes, local)`
and read `app.services.background` after boot. Supply the actor's own
`Jobs` or `Runner` when executing work. Avoid capturing a database pool
in a provider shared between actors.

- Duplicate job identities, repeated task names and invalid rules return
  `InvalidRegistration` before any claim. An unknown queue returns
  `UnknownJob`. An unknown kind or version on a registered queue follows
  the selected consumer's retry and quarantine policy.
- `registry.background.run_at(runner, minute)` dispatches matching
  package tasks in registration order followed by application tasks.
  Each result is retained. One failure leaves later tasks eligible.
  The runner controls locking, replay protection and outcome hooks.

### Register plugin feature flags

The [notification plugin](../examples/providers/src/providers/Delivery.terl)
binds an optional `turlo-flags` provider to a typed feature. Each application
selects its own settings. The callback runs when the application asks for a
decision.

```terlan
pub impl Extension for Alerts {
    (alerts: Alerts) contribute(): Package ->
        let flag = alerts.flag;
        Package("alerts").feature(flag, flag.using(alerts.settings)).
}.
```

Use `app.services.features.enabled(flag, subject)` for a fresh decision
or `registry.features.enabled(flag, subject)` with a resolved registry.
Supply a trusted subject identifier. A missing provider setting uses the
registered fallback. Provider errors propagate. Check authorization separately.

Applications can also declare a key without the optional package.
The [PostgreSQL example](../tests/Cache.terls) uses a named Terlan type.

```terlan
type Beta.
impl FeatureKey for Beta {
    (key: Beta) feature_name(): String -> "beta".
}.

north(subject: String): Result[Bool, Error] -> Ok(subject == "north/accounts/7").
```

Register it with `Package("preview").feature(Beta, north)` inside a plugin
or `Packages().feature(Beta, north)` in the application. Both use the same
namespace. Blank names, names with outer whitespace and repeated names fail
resolution with `InvalidFeature`. An unregistered key returns `UnknownFeature`,
even if a prior installation left a forced value.

For a stable assignment, bind the [shared store](cache.md#share-cache-entries-and-feature-decisions)
to an account and call `scoped.enabled(Beta, registry.features)`. The account's
feature scope supplies the subject. Only the first unforced lookup evaluates
the resolver. Later reads use the saved decision or an override.

**Cleanup deletes stored decisions and overrides.** Use
`store.purge_undefined(registry.features, limit)` only with the complete
catalog for that store. An empty catalog protects no assignments. The call
removes at most `limit` unregistered rows across subjects, skipping locked
rows, ordinary cache keys and other stores. It returns the number removed.
Include all active definitions during rolling deployments.

### Compose failure policies and logging

Install [typed failure policies](../src/turlo/http/Failures.terl) for the same
domain error type. Each extension contributes its ordinary package declarations.
Use `Package("reports").log(sink)` to install a log handler. The
[reports application](../tests/replies/src/replies/Http.terl) uses one sink for
all its managed routes.

```terlan
let services = Packages().errors(Capture(path = log), failures);
when { Ok(policy) <- services.resolve_failures(env) } else { _ -> RouteSet() };
```

Use `resolve_failures` for route construction and offline export. It checks
the package declarations without running startup or shutdown hooks. In an
application with a lifecycle, use `app.services.failures()` after boot.
Pass the resulting policy to `Responses.managed`. Chain another
`.errors(provider, register)` for each additional extension. Supply
`app.services.failures(local)` when the application has its own policy.

| Operation | Order and behavior |
| --- | --- |
| `on` | Check application mappings first, then plugins in reverse installation order. Within one policy the first matching rule wins. |
| `ignore` | Any matching incident predicate suppresses every reporter and the incident log. Response handling still runs. |
| `report_to` | Report server failures to plugins in installation order, then application reporters and the logger. |
| `adjust` | Transform the negotiated error response in installation order, with the application last. Preserve its documented status and representation. |
| `without_input` | Combine all exclusions. A field also excludes dotted and bracketed descendants. |

Use `verified.flash_input(policy, fields)` with an explicit list of public
string pairs and read each saved value with `web.take_flash(request, name)`.
Keep credentials out of the list. The ordinary `flash` method stores the
message supplied by the caller directly.

An application wrapper registered with `Packages().log(handler)` runs
outside plugin handlers. Later plugins wrap earlier plugins. Implement
[`LogHandler`](../src/turlo/observability/Logging.terl) and call `next(entry)`
once to forward or omit the call to filter. Use `app.services.logger.info`
and `.warning` with fixed operation labels. The logger includes the host
request ID when available. No destination is installed by default.
The [consumer test](../tests/PluginErrors.terls) exercises ordering, filtering
and isolation between booted applications.

### Select plugin drivers

Use `Drivers[Key, Driver]` from `turlo.foundation.Extensions` to select
an implementation at startup. The [providers example](../examples/providers/scripts/CheckProviders.terls)
uses a closed set of keys for two independent driver families.

```terlan
type Primary.
type Backup.
type Backend = Primary | Backup.

mailers(office: PostOffice): List[{Backend, Mailer}] ->
    [{Primary, Mail.transport(office.inbox)}, {Backup, Mail.transport(MailOffline)}].
```

An extension contributes its normal package declarations through `add`.
The second argument supplies the available drivers. Translate any external
configuration into a typed key at the application boundary.

```terlan
let defaults = Drivers[Backend, Mailer]().add(office, mailers);
let local = defaults.driver(Primary, Mail.transport(inbox));
when {
    Ok(selected) <- local.select(Primary);
    Ok(plan) <- selected.bootstrap(environment);
    Ok(app) <- plan.boot(environment)
} else { Err(reason) -> Err(reason) };
letter.send(app.services.value)
```

The example shows the submission step. Call `app.shutdown()` when a
manually owned application finishes, including after a failed submission.
An application entry takes precedence over the corresponding plugin default
and leaves the original plan unchanged. Two plugin entries or two application
entries for the same key return `DuplicateDriver` during selection, even for
an unselected key. A missing choice returns `UnknownDriver`.

Use `mail.combine(flags)` on two selected plans to bootstrap both families
together. Their values form a typed pair and their declarations are checked
together. Add shared packages only once. Use `.map` to name the fields if
the application exposes a service record.

| Consumer | Selected value |
| --- | --- |
| [Text mail and feature decisions](../examples/providers/scripts/CheckProviders.terls) | `Mail.transport(backend)` and `Flags.source(provider)` adapt different trait implementations to a common type within each family. |
| [Browser sessions](../tests/SessionStore.terls) | Pass the selected store to `Browser.sessions`. Its handle type stays concrete. |
| [Queue](../tests/Jobs.terls) and [shared cache](../tests/Cache.terls) | Select a factory, then pass it the current actor's pool. Keep connections out of registration callbacks. |

### Use a typed plugin service

An `Extension` can supply an application service as well as register its
own commands and handlers. The [release package](../examples/status-extension/src/status_extension/Release.terl)
captures the same `Release` value in its `/release` route and `release:check`
command. The [consumer](../examples/providers/src/providers/Startup.terl)
keeps that service and installs the status page alongside it.

```terlan
Packages()
    .service(Release(version))
    .add(StatusPage)
    .bootstrap(environment)
```

The result contains a `Bootstrap[Unit, Provided[Release]]`. After boot,
call `app.services.value.matches("0.1.0")` to check the release directly.
`app.services.routes` supplies the mounted declarations for inspection.
The framework installs package routes, middleware, commands and lifecycle
hooks. Pass a base `RouteSet` as the second argument to `bootstrap` to
include application routes. Package and route collisions fail before boot.
Use the database-aware registry installation below for `db:seed`.

Use `service` for values application code needs and `add` for packages that
only contribute behavior. A second `service` call pairs the values in order.
Use `map` to give the pair named fields, as in the
[two-service test](../tests/Extensions.terls). Each position has its own
compile-time type. A repeated package name fails registration, even if the
values differ. There is no global lookup by type or name.

Construct immutable service values before registration. Resolve private
package settings from the supplied environment. Open actor-local resources
inside request or job scopes. Registration and `map` run immediately, so
keep both free of I/O.

### Ship package views and assets

Declare a page with `Package.view`. The callback takes a `Request` and returns
`Template.Html`, so a package and its consumer can use the same typed
Terlan HTML templates as application handlers. The [release extension](../examples/status-extension/src/status_extension/Release.terl)
provides a [default template](../examples/status-extension/src/status_extension/release.terl.html)
and a public stylesheet.

```terlan
let style = Asset("release.css", Stylesheet, release.#css);
let package = Package("release").asset(style);
let details = Details(version = release.#version, stylesheet = package.asset_url(style));
let render = release.#page;
package.view("/about", (_request: Request) -> render(details))
```

The page lives at `/about`. The package name scopes the generated stylesheet
URL to `/vendor/release/release.css`. The page, assets and ordinary routes
share conflict checks, middleware and route discovery. Registration does
not call the renderer. Use a regular handler when a page needs to return
different status codes or perform its own admission checks.

To offer an override, expose a function parameter or receiver that accepts
the package's typed view data. The [consumer](../examples/providers/src/providers/Http.terl)
keeps the same public links while replacing the template and stylesheet.

```terlan
Release(version).view(edition).stylesheet(".edition { color: navy; }")
```

Import the asset types from `turlo.http.PackageWeb`. `Asset` embeds UTF-8
content and accepts `Stylesheet`, `Script` or `Svg`. `AssetFile` also accepts
`Png` and `Jpeg`. Its third argument is a trusted file path relative to the
deployed web package. Supply that file when deploying. The route never
constructs a filesystem path from request data. Use a single package name
and slash-separated asset names made of ASCII letters, digits, underscores,
hyphens and dots. Empty segments and segments starting with a dot are invalid.

Run `make test-package-web` to exercise the default and customized
presentations over HTTP.

### Install plugin middleware

Import `turlo.routing.RouterFilters.RouterFilters` in the provider. The same
`RequestFilter` and `ResponseFilter` implementations work on a package and
on a router. An extension can contribute either filter without declaring routes.

```terlan
Package("maintenance").filter(Admission).response_filter(RetryHint)
```

Filters apply across the application, including routes from other packages.
To limit a filter to one path, inspect the request as the
[status extension](../examples/status-extension/src/status_extension/Status.terl)
does for `/status`. Request filters run in installation order until a filter
responds or the handler runs. Response filters run in reverse order, including
on early responses. Repeated registrations are cumulative.

Use `app.router()` to serve the installed pipeline. Mounting the route
declarations alone skips application middleware. Route inspection, OpenAPI
export and commands never dispatch the filters. A separate bootstrap keeps
its own filter sequence.

### Register package seeders

Declare seeders in dependency order in the provider's `contribute()` method.
Each callback receives the package's private settings and a borrowed
`Session`. Use that session for every participating write. Return
`Result[Unit, Error]` so the transaction owner can roll back a failed run.

```terlan
Package("catalog")
    .setting("DEPOT_LABEL", "Main")
    .seeder("depots", depot)
    .seeder("books", item)
```

The application can replace a package step or append its own. An application
step accepts just the borrowed session. Here `replacement` still runs before
`books` even though the application declares it last.

```terlan
let packages = Packages().add(CatalogDefaults).seeder("depots", replacement);
when { Ok(registry) <- packages.resolve(environment) }
else { Err(reason) -> Err(reason) };
Ok(registry.install(plan, session_for, Database.connect_default)).
```

The database-aware `install` overload registers `db:seed` on the same bootstrap
as the package commands, middleware and lifecycle hooks. `session_for` selects
the database session from application services at dispatch. The ordinary
`install(plan)` keeps database commands optional. Neither form writes data
during registration or boot.

- `db:seed` runs all package steps in installation order, then any additional
  application steps. They share a transaction. A borrowed transaction remains
  under its caller's control.
- `db:seed depots` runs only the named step. An unknown name or extra argument
  returns `UnknownSeeder` before requesting a session.
- `registry.seeds()` returns a composable [Seeds](../src/turlo/orm/Seeders.terl)
  plan. `registry.seeder("depots")` returns a result containing one plan.

Two packages declaring the same name or two application declarations with
the same name fail resolution. An existing `db:seed` command conflicts at boot.
See the [inventory example](../examples/inventory/scripts/VerifySeeders.terls)
for named dispatch, dependency ordering and rollback.

### Register plugin lifecycle hooks

An `Extension` can add callbacks alongside its routes, commands and migrations.
Import the stage atoms from `turlo.foundation.Lifecycle` and register only the ones
the package needs. The `Stage` union accepts `Configured`, `Ready` and `Stopping`.

```terlan
Package("metrics")
    .setting("METRICS_PATH", "metrics.log")
    .on(Configured, validate_path)
    .on(Ready, check_collector_settings)
    .on(Stopping, flush_metrics)
```

Each callback takes a `Map[String, String]` of the package's declared settings
and returns `Result[Unit, Error]`. The [status package](../examples/status-extension/src/status_extension/Status.terl)
uses a configuration check to keep its command output on one line. Registration
and resolution leave the hooks idle.

| Stage | When it runs | Failure handling |
| --- | --- | --- |
| `Configured` | After application configuration, before services are created | Reject startup immediately. Use this stage for validation only. |
| `Ready` | After services and routes are built, before the app is returned | Stop the rejecting package and all earlier packages, then release application services. |
| `Stopping` | On shutdown, before application cleanup | Attempt every remaining hook. A startup or work error takes precedence over cleanup errors. |

Startup follows package order and then callback declaration order. Shutdown
reverses both. A stopping callback must tolerate partial startup. A package
with only a stopping callback participates when startup reaches it.

Use `plan.run` for commands and workers. With manual boot, call `app.shutdown()`
once. For HTTP, `app.router()` transfers shutdown to the server. Each retiring
generation waits for its last request and then runs its own callbacks.
HTTP runs `Configured` and `Ready` during router construction, before the
server accepts requests. Terlan requires finite local computation here.
Keep those hooks and any failed-startup cleanup free of I/O. Normal HTTP
shutdown uses the [server cleanup rules](bootstrap.md#share-application-startup-across-http-and-commands).
Generated route discovery and OpenAPI inspection read declarations without booting plugins.
See the [failure checks](../tests/PluginLifecycle.terls) and run
`make test-application-shutdown` for reload and termination coverage.

---

Previous · [Application startup](bootstrap.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Application design](architecture.md)
