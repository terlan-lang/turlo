[Documentation](REFERENCE.md) / Getting started

# Inventory and task examples

## Rehearse an inventory release

Run `make test-release-db` with Docker and the PostgreSQL-enabled Terlan toolchain. It uses a temporary application, a fresh PostgreSQL database and the bundled Git pin. The API build requires no application npm install.

Each run scaffolds two scoped resources, applies migrations and takes a
schema snapshot. The test edits stock through the packaged HTTP service.
The [worker](../tests/release/InventoryWorker.terls) reads the committed
revision, queues a delayed notice, checks that early polling finds no work
and simulates a failed inbox. The upgrade checks the application sources,
lockfile and migration checksums before a rebuilt worker replays the
quarantined job. The final check expects a single accepted delivery.

## Run the example

Generated apps expose `Database.connect_driver(driver, url)` for explicit driver selection. The provider selected during generation is registered there. An unknown name returns an `UnregisteredDriver` error before opening a connection. `connect_default(url)` selects that registered provider.

Turlo uses the Terlan 0.0.11 development compiler with support for `Response().json({a: 1, b: "b"})`. The CLI and Makefile use `terlc` and `terlan-migrations` from your `PATH`. Set `TERLC` or `TERLAN_MIGRATIONS` to override them for a command. The HTTP tests use `curl`.

`make test-json` checks literal record lists and unions of encodable values through
`Json.encode`, `Json.object().put`, and `Response().json`. The
[executable checks](../tests/JsonValues.terls) compare serialized values, including
mixed lists, nested records, concatenated literal rows, function-local page
construction, and both branches of union-returning functions.

```sh
make check test
make serve
```

From a second terminal, preview a draft.

```sh
curl -i http://127.0.0.1:8080/tasks/preview \
  -H 'Content-Type: application/json' \
  -d '{"title":"  first task  "}'
```

The endpoint returns HTTP 200 with `{"title":"first task"}`. It trims the title and has no storage side effects. The example builds as a standalone VM service and requires no frontend tooling.

---

Previous · [Framework API](api.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Application startup](bootstrap.md)
