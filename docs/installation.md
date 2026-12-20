[Documentation](REFERENCE.md) / Getting started

# CLI and deployment

## Create an API application

### Compiled commands

When building Terlan from a sibling checkout, enable PostgreSQL in the
application runtime as well as the standalone worker. The compiled
application can run its own embedded worker.

```sh
(cd ../terlan && cargo build --locked -p terlan --features postgres-libpq \
  --bin terlc --bin terlan-vm --bin terlan-native-worker --bin terlan-serve-runtime-trusted)
```

With the matching Terlan development tools on PATH, run these commands from
the Turlo checkout. The default installation uses `~/.local/bin` and
`~/.local/share/turlo`. Include `~/.local/bin` on PATH.

```sh
make install
turlo new inventory
cd inventory
turlo build
_build/bin/inventory list
_build/bin/inventory route:list --json
_build/bin/inventory serve --port 8080
```

The installed CLI defaults to PostgreSQL. Rebuild after changing application
commands. The compiled application serves HTTP by default and runs named
commands without a compiler or project shell wrappers. The installed
development kit still uses shell helpers for scaffolding, dependency
restoration, model generation and migrations. For a custom installation
prefix, set `TURLO_HOME` to its `share/turlo` directory.

Run `make test-compiled-commands` to install a temporary CLI, create an app,
restore its dependencies offline and compare the CLI's command output with
the compiled app. The check runs the app outside the project with no tools
on its search path and verifies the health endpoint and AngularTS page.

### Legacy shell launcher

From a Turlo release directory, generate an application with the PostgreSQL
adapter and run its local CLI.

```sh
bin/turlo new ../inventory-api --database postgres
cd ../inventory-api
./turlo route list
./turlo config check
./turlo serve --host 127.0.0.1 --port 8080
```

Install the Terlan 0.0.11 development tools on PATH. Keep the matching
`terlc`, `terlan-vm`, `terlan-native-worker` and `terlan-serve-runtime-trusted`
binaries together. Install `terlan-migrations` for migration commands.
Use a build with PostgreSQL support and install libpq. The shell tooling
uses Git, a POSIX shell and GNU coreutils and findutils. The tested host is
Linux. The compiler, adapter and Turlo repositories need no particular
layout on the application host.

### Reproduce a build from a clean checkout

Keep `vendor/turlo`, `vendor/turlo.sha256`, `terlan.toml`, `terlan.lock`,
application sources, UI files, scripts and migration history in version
control. The manifest references the framework snapshot by a relative
path. The installed CLI provides the generators. The Terlan scripts in
`vendor/turlo/scripts` emit migrations for the framework version in the
project. Generate only the migrations for services the app uses. For
example, [Live Events](endpoints.md#live-events) uses `Broadcast.terls`. Projects created with
the legacy launcher should also keep their `./turlo` script.
Edit application code outside `vendor/turlo`. Exclude caches, build outputs
and secrets from version control.

```sh
turlo install
turlo build
```

Installation compares the framework files with the recorded SHA-256 list,
restores the locked PostgreSQL commit and checks the project without
rewriting its lock. The checksums detect accidental changes. Review and
trust the release before executing its tools. The [release mirror](../distribution/README.md)
holds the verified Git revision and the SQL verifier. The default installer
can therefore restore the pinned revision offline. A bare `terlc package fetch`
against GitHub needs that revision published or cached first.

Use `--checkout DIRECTORY` for a local adapter checkout or `--rev COMMIT`
for a specific published commit. An override outside the mirror must be
available from GitHub or preseeded in the compiler's package cache.
The generated `Database.connect_default(url)` delegates to the selected
provider. PostgreSQL templates use the package's `sql-verifier-v1.wasm`.
MySQL remains deferred.

### Deploy the HTTP application and workers

1. Run `turlo install` and `turlo build` in a clean release directory.
   Supply runtime settings through the service environment. Never put
   credentials in the framework snapshot or a shell command committed to Git.
2. Run `turlo config check` with that environment. This boots the actual
   application, rejects a blank `TURLO_APP_NAME` and checks supplied database
   settings with a read-only query. Health-only apps may omit storage.
   Use `--database` to require a live database. Use `--resources` to require
   a nonblank `TURLO_PROJECT`, a valid `TURLO_TOKEN_SHA256` and a reachable
   database. The plain command selects this last check when generated
   resource mappings exist. When running the standalone executable outside
   the project, use `config:check --resources` explicitly. Replace the guard
   check if you change the policy.
3. Review `turlo migrate plan` and run `turlo migrate` once from a
   release job if the app has migrations. Verify application-specific
   grants and schema separately. Use compatible migrations during upgrades.
4. Run the executable named by `_build/terlan-package-build.json` under
   your supervisor, for example `_build/bin/inventory-api --host 127.0.0.1 --port 8080`.
   The executable embeds its HTTP resources. Keep the checked release
   and tools available for commands. Verify `GET /health` and a scoped
   application request before shifting traffic. Health checks only report
   process liveness.
5. For apps that register a worker, schedule `_build/bin/inventory-api queue:work --once`
   under a supervisor with a bounded restart delay. Start a fresh process
   from the new release after draining the prior worker. Verify a queued
   job and check retry or failed-job state before retiring the old release.

### Upgrade an existing generated PostgreSQL app

Start in a clean release copy. Back up the database and retain the current
release. Run the **new release's** CLI from the application root.

```sh
turlo upgrade
turlo build
turlo config check --database
```

The installed CLI copies the modules listed by the release. A missing
module stops generation or upgrade. The upgrade checks the framework
source directly, then checks the application and console in a clean
temporary directory outside the project. Set `TMPDIR` outside the app
if you override the system default. A compiled project receives only the new `vendor/turlo`
snapshot and `vendor/turlo.sha256`. Its manifest, PostgreSQL lockfile,
plugin registrations, workers and migration history stay in place.
The upgrade does not apply migrations. Rebuild before running application
commands so they execute the new release.

Projects with a managed shell launcher keep that layout. Their upgrade
also refreshes the launcher and managed manifest entry. It replaces a
previous console only when its contents match a known stock template.
A locally edited framework snapshot must be reconciled
before upgrading. Review the diff, then follow the deployment steps
including migration and worker restart. If a rollout fails, switch back
to the previous release only if it supports the migrated schema. Otherwise
stop writers and use the application's tested recovery plan.

Run `make test-plugin-install` for the installed CLI's upgrade and failure
checks and `make test-release-db` for inventory worker recovery. The
shell launcher fixtures use `make test-distribution` and `make test-upgrade-db`.

---

[Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Application structure](structure.md)
