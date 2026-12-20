[Documentation](REFERENCE.md) / Application architecture

# Application startup

## Share application startup across HTTP and commands

The generated `Http.bootstrap()` prepares plugin registrations from the
environment supplied to each boot. The [generated HTTP module](../templates/api/Http.terl.in)
shares its settings parser, service provider and routes with the compiled
commands. For example, it registers the application's `about` command with one call.

```terlan
Bootstrap(settings, provide, routes).command("about",
    Signature("Show the application name").flag("json").handler(about))
```

Run `../turlo/bin/turlo command` to list commands. Run
`TURLO_APP_NAME='Inventory' ../turlo/bin/turlo command about` to print
the validated name. Add application-specific environment keys to the list
in `src/<namespace>/Main.terl`. Plugin setting keys are included automatically.
Command handlers receive the services
and a list of arguments, and return a status from 0 to 255 or an error.
The [signature adapter](../src/turlo/console/Commands.terl) passes typed input to the
handler. Try `turlo command about --help` or `turlo command about --json`.

```terlan
Signature("Seed samples").argument("name").integer("count", 4).flag("dry-run").handler(seed)
```

The `seed` function receives the services and a `turlo.console.Commands.Input`.
Use `input.text("name")`, `input.number("count")` and `input.enabled("dry-run")`.
Text and integer lookups return options. The integer defaults to four in
this example. Pass `--count 2` or `--count=2`. A standalone `--` makes all
remaining words positional. A lone `--help` or `-h` prints the signature
without executing the handler. Unknown or repeated options, malformed
integers and extra or missing arguments produce a diagnostic and status 2.

Use `.argument("id").optional_argument("delay")` to accept an optional
trailing value. Required positional arguments must come first.
`input.text("delay")` returns `None` when omitted and `Some("")` for an
explicit empty string. See the [tasks commands](../examples/tasks/src/tasks/Operations.terl)
for queue retries, seeding, schedules, workflows and trace inspection.
The seed command preserves its original usage status of 1 and its trailing
`true` line on success. From the framework directory, run `make test-task-commands-db`
to exercise the registry against a fresh PostgreSQL database, including
delayed retry, processing and trace inspection.

Declare `.flag("json")` and use `input.output("Ready", {ready: true})`
to render text or JSON from the same handler. This returns a string so you
can print it, write it to a file or compare it in a test.

New apps use [Discovery.run](../src/turlo/console/Discovery.terl) in one generated
`scripts/Console.terls` entry point. It registers `route:list` and
`openapi:export` with the same duplicate checks as your own commands.
Both run with an empty environment snapshot. Other commands receive only
the keys listed in the entry point.

The CLI translates `turlo queue work --once` to `turlo command queue:work --once`.
The same convention applies to the supported schedule, workflow, queue,
trace, route and OpenAPI commands. Register `seed` directly for `turlo seed`.
Supply application-specific handlers for these optional commands. An existing
standalone feature script keeps precedence over its alias during upgrades.
Explicit `turlo command NAME` always uses the registry.

On Linux with `setsid` and GNU `env`, the CLI forwards HUP, INT and TERM to
the compiler and VM process group and returns 129, 130 and 143 respectively.
On hosts without these tools it terminates the compiler directly. A forced
signal can interrupt application cleanup. Use normal command returns for
work that depends on shutdown hooks.

Each boot validates command names, parses settings once and builds services
once. Use `plan.providing(test_provider)` to replace the provider for one test.
For commands and workers, `plan.run(environment, work)` runs all
`.on_shutdown(hook)` callbacks in reverse order after success or failure.
The work error takes precedence, followed by the first cleanup error.
Manual and in-process owners call `app.shutdown()` once after their work.
For HTTP, return `app.router()` from the generated `configure_router`.
Register cleanup once on the existing bootstrap, for example
`Bootstrap(settings, provide, routes).on_shutdown(release)`.
The callback receives the configured services and returns `Result[Unit, Error]`.
The router captures the services and hooks when the app boots. The server
runs them in reverse registration order after the retiring generation's
last handler finishes. A replacement can serve requests during that drain.
Hooks returning errors still allow later hooks to run. The server reports
the first error. Avoid putting sensitive values in diagnostics.

Keep startup pure and cleanup short. The shutdown callback runs on a fresh
VM actor. It can use synchronous filesystem and environment operations in
the trusted profile. Database calls, timers and mailbox waits are unsupported.
Release actor-owned resources in their own request or worker scope.
Forced process exit can skip cleanup. Offline discovery uses default settings
and never invokes the callback. Keep route paths and methods independent of
configuration.

The [lifecycle fixture](../tests/lifecycle/src/lifecycle/Http.terl) demonstrates
two hooks sharing configured services. Run `make test-application-shutdown`
to exercise an overlapping reload and termination with held HTTP requests.

Use `Scope(open = acquire, close = release).within(job, work)` for job dependencies and
`Scope(open = acquire, close = release).handler(work, failure)` for a request handler.
Each call releases its local resources after either result. Create a fresh
`Memo[T]()` inside the scope and use the table returned by
`memo.remember(key, load)` for the next lookup. Failed loads can be retried.
See the [bootstrap](../tests/Bootstrap.terls) and [scope](../tests/Scopes.terls) tests.

---

Previous · [Inventory and task examples](examples.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Plugins](plugins.md)
