[Documentation](REFERENCE.md) / Database and models

# Resource generation

## Scaffold a PostgreSQL resource

In a fresh PostgreSQL app, put `turlo/bin` on your path and declare the
model, table and writable fields once. Use lowercase identifiers that are
valid in both Terlan and PostgreSQL. The generated fields are required and
public. Keep secrets out of this list.

```sh
turlo make resource Product products name:text,quantity:int,active:bool
```

Review the new SQL under `db/migrations` before applying it. The command
doesn't connect to the database. It reserves `project` for the authorized
scope, `code` for a client-supplied text key and `revision` for optimistic
updates. Supported field types are `text`, `int` (PostgreSQL bigint) and
`bool`. For existing tables or richer types use the model mappings below.

With `TERLAN_DATABASE_URL` pointing to your development database, run

```sh
turlo migrate
turlo migrate snapshot
turlo model generate
terlc run tests/TestProduct.terls
turlo route list
turlo openapi export
```

| File | Where to make changes |
| --- | --- |
| `db/resources/Product.model` | Review writable and public fields before generation. The generator reads `db/models` first, then these mappings in filename order. |
| `src/inventory_api/Product.terl` | Generated mapper, request validation, CRUD handlers and schemas. Run `turlo model check` to detect drift. Generation refuses to replace differing source. |
| `src/inventory_api/ProductResource.terl` | Customize application policy here. The default grants one bearer access to one project. |
| `src/inventory_api/ProductFactory.terl` | Edit the sample data for tests and seeds. |
| `src/inventory_api/Mounted.terl` | Managed registry. Add custom routes in `Http.terl`. The generator refuses to replace a modified registry. |
| `tests/TestProduct.terls` | Extend the generated offline factory, policy and OpenAPI checks. |

The example uses the namespace for `inventory-api`. The resource and factory
remain in `db/resources` as `.pending` files until the models have passed
verification against the snapshot. This lets the migration script compile
before the new model exists. Use `turlo model generate` without extra
arguments to activate the pending resources.

For a local session, set `TURLO_PROJECT=demo` and `TURLO_TOKEN_SHA256` to
the SHA-256 hex digest of your development bearer token. Export both, run
`turlo build` followed by `_build/bin/inventory-api serve`, and send the token as a bearer credential. The collection
at `/projects/demo/products` accepts GET and POST. A POST body can be
`{"code":"w1","name":"Cog","quantity":3,"active":true}`. GET, PATCH and
DELETE use `/projects/demo/products/w1`. Send the current revision on edits,
for example `{"revision":1,"quantity":4}`. Missing credentials in the server
configuration disable the resource. After changing policy or sample data,
rerun the generated test and restart the server. Run `make test-resource-db`
in the framework checkout for the two-resource PostgreSQL integration suite.

---

Previous · [Live records and lists](live.md) &nbsp; | &nbsp; [Contents](REFERENCE.md) &nbsp; | &nbsp; Next · [Schema migrations](migrations.md)
